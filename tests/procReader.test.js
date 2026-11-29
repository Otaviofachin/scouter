import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import {assertEqual, assertTrue, finish} from './assert.js';
import {readSnapshot, readProcess} from '../scouter@otaviofachin/procReader.js';

async function runTests() {
    const startedAt = GLib.get_monotonic_time();
    const snapshot = await readSnapshot(new Gio.Cancellable());
    const elapsedMs = (GLib.get_monotonic_time() - startedAt) / 1000;
    print(`readSnapshot: ${snapshot.processes.length} processos em ${elapsedMs.toFixed(0)} ms`);

    assertTrue(snapshot.meminfo.totalKiB > 0, 'meminfo tem total');
    assertTrue(snapshot.processes.length > 0, 'leu algum processo');
    assertTrue(snapshot.processes.some(process => process.pssKiB > 0), 'algum processo tem PSS');
    assertTrue(snapshot.processes.every(process => typeof process.comm === 'string'), 'todo processo tem comm');

    const ownProcess = snapshot.processes.find(process => process.pid === new Gio.Credentials().get_unix_pid());
    assertTrue(ownProcess?.exePath?.endsWith('gjs-console') || ownProcess?.comm === 'gjs', 'pid numerico casa com o proprio gjs');

    assertEqual(await readProcess('999999999', new Gio.Cancellable()), null, 'PID inexistente vira null');

    const cancelled = new Gio.Cancellable();
    cancelled.cancel();
    let cancelError = null;
    try {
        await readSnapshot(cancelled);
    } catch (error) {
        cancelError = error;
    }
    assertTrue(cancelError?.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED), 'cancelado rejeita com CANCELLED');
}

const loop = new GLib.MainLoop(null, false);
runTests()
    .catch(error => assertEqual(String(error), 'sem erro', 'execucao sem excecao'))
    .finally(() => loop.quit());
loop.run();
finish();
