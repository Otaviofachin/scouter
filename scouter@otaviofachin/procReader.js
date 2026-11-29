import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {parseMeminfo, parsePssKiB} from './memory.js';

Gio._promisify(Gio.File.prototype, 'load_contents_async', 'load_contents_finish');
Gio._promisify(Gio.File.prototype, 'enumerate_children_async', 'enumerate_children_finish');
Gio._promisify(Gio.File.prototype, 'query_info_async', 'query_info_finish');
Gio._promisify(Gio.FileEnumerator.prototype, 'next_files_async', 'next_files_finish');
Gio._promisify(Gio.FileEnumerator.prototype, 'close_async', 'close_finish');

const PROC_PATH = '/proc';
const ENUMERATION_BATCH_SIZE = 256;
const DELETED_EXE_SUFFIX = ' (deleted)';
const textDecoder = new TextDecoder();

/**
 * @typedef {import('./memory.js').Meminfo} Meminfo
 * @typedef {import('./memory.js').ProcessSample} ProcessSample
 */

/**
 * @param {Error} error
 * @returns {boolean}
 */
export function isCancelled(error) {
    return error instanceof GLib.Error && error.matches(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED);
}

async function readText(path, cancellable) {
    const [contents] = await Gio.File.new_for_path(path).load_contents_async(cancellable);
    return textDecoder.decode(contents);
}

async function readTextOrNull(path, cancellable) {
    try {
        return await readText(path, cancellable);
    } catch (error) {
        if (isCancelled(error))
            throw error;
        return null;
    }
}

async function readExePath(pid, cancellable) {
    try {
        const info = await Gio.File.new_for_path(`${PROC_PATH}/${pid}/exe`).query_info_async(
            'standard::symlink-target', Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS,
            GLib.PRIORITY_DEFAULT, cancellable);
        const target = info.get_symlink_target();
        return target?.endsWith(DELETED_EXE_SUFFIX) ? target.slice(0, -DELETED_EXE_SUFFIX.length) : target;
    } catch (error) {
        if (isCancelled(error))
            throw error;
        return null;
    }
}

function isQemuProcess(exePath, comm) {
    const exeName = exePath ? exePath.slice(exePath.lastIndexOf('/') + 1) : '';
    return exeName.startsWith('qemu-system') || comm.startsWith('qemu-system');
}

async function readQemuCmdline(pid, cancellable) {
    const cmdline = await readTextOrNull(`${PROC_PATH}/${pid}/cmdline`, cancellable);
    return cmdline?.replaceAll('\0', ' ').trim() ?? null;
}

/**
 * Reads one process; unreadable or vanished processes resolve to null.
 *
 * @param {string} pid
 * @param {Gio.Cancellable} cancellable
 * @returns {Promise<ProcessSample|null>}
 */
export async function readProcess(pid, cancellable) {
    const smapsRollup = await readTextOrNull(`${PROC_PATH}/${pid}/smaps_rollup`, cancellable);
    const pssKiB = smapsRollup === null ? null : parsePssKiB(smapsRollup);
    if (pssKiB === null)
        return null;

    const [comm, exePath] = await Promise.all([
        readTextOrNull(`${PROC_PATH}/${pid}/comm`, cancellable),
        readExePath(pid, cancellable),
    ]);
    if (comm === null)
        return null;

    const trimmedComm = comm.trim();
    const cmdline = isQemuProcess(exePath, trimmedComm) ? await readQemuCmdline(pid, cancellable) : null;
    return {pid: Number(pid), exePath, comm: trimmedComm, cmdline, pssKiB};
}

async function listProcessIds(cancellable) {
    const enumerator = await Gio.File.new_for_path(PROC_PATH).enumerate_children_async(
        'standard::name', Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_DEFAULT, cancellable);
    const processIds = [];
    try {
        let batch = await enumerator.next_files_async(ENUMERATION_BATCH_SIZE, GLib.PRIORITY_DEFAULT, cancellable);
        while (batch.length > 0) {
            for (const info of batch) {
                const name = info.get_name();
                if (/^\d+$/.test(name))
                    processIds.push(name);
            }
            batch = await enumerator.next_files_async(ENUMERATION_BATCH_SIZE, GLib.PRIORITY_DEFAULT, cancellable);
        }
    } finally {
        await enumerator.close_async(GLib.PRIORITY_DEFAULT, null);
    }
    return processIds;
}

/**
 * Reads /proc asynchronously. Rejects with Gio.IOErrorEnum.CANCELLED when cancelled.
 *
 * @param {Gio.Cancellable} cancellable
 * @returns {Promise<{meminfo: Meminfo, processes: ProcessSample[]}>}
 */
export async function readSnapshot(cancellable) {
    const [meminfoText, processIds] = await Promise.all([
        readText(`${PROC_PATH}/meminfo`, cancellable),
        listProcessIds(cancellable),
    ]);
    const processes = await Promise.all(processIds.map(pid => readProcess(pid, cancellable)));
    return {
        meminfo: parseMeminfo(meminfoText),
        processes: processes.filter(process => process !== null),
    };
}
