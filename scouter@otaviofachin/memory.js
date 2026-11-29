const KIB_PER_MIB = 1024;
const KIB_PER_GIB = 1024 * 1024;
const DEFAULT_TOP_COUNT = 5;

const MEMINFO_FIELDS = {
    MemTotal: 'totalKiB',
    MemAvailable: 'availableKiB',
    SwapTotal: 'swapTotalKiB',
    SwapFree: 'swapFreeKiB',
};

const DOCKER_GROUP = {key: 'docker', label: 'Docker', showCount: false};
const VERSION_LIKE_NAME = /^[\d.]+$/;

/**
 * @typedef {object} Meminfo
 * @property {number} totalKiB
 * @property {number} availableKiB
 * @property {number} swapTotalKiB
 * @property {number} swapFreeKiB
 */

/**
 * @typedef {object} ProcessSample
 * @property {number} pid
 * @property {string|null} exePath target of /proc/<pid>/exe, null when unreadable
 * @property {string} comm contents of /proc/<pid>/comm (kernel truncates it to 15 chars)
 * @property {string|null} cmdline only read for qemu processes
 * @property {number} pssKiB
 */

/**
 * @typedef {object} ProcessGroup
 * @property {string} key
 * @property {string} label
 * @property {boolean} showCount
 * @property {number} kib
 * @property {number} count
 */

/**
 * @param {string} text contents of /proc/meminfo
 * @returns {Meminfo}
 */
export function parseMeminfo(text) {
    const meminfo = {totalKiB: 0, availableKiB: 0, swapTotalKiB: 0, swapFreeKiB: 0};
    for (const line of text.split('\n')) {
        const match = /^(\w+):\s+(\d+)/.exec(line);
        if (match && Object.hasOwn(MEMINFO_FIELDS, match[1]))
            meminfo[MEMINFO_FIELDS[match[1]]] = Number(match[2]);
    }
    return meminfo;
}

/**
 * @param {string} text contents of /proc/<pid>/smaps_rollup
 * @returns {number|null}
 */
export function parsePssKiB(text) {
    const match = /^Pss:\s+(\d+)/m.exec(text);
    return match ? Number(match[1]) : null;
}

function basename(path) {
    return path.slice(path.lastIndexOf('/') + 1);
}

function isDockerProcess(exePath, name, cmdline) {
    if (exePath?.startsWith('/opt/docker-desktop/'))
        return true;
    if (name.startsWith('com.docker.') || name === 'Docker Desktop')
        return true;
    return name.startsWith('qemu-system') && Boolean(cmdline?.includes('docker-desktop'));
}

/**
 * Process name: the executable's basename, or comm when there is no exe or the
 * executable is named after a version (e.g. ~/.local/share/claude/versions/2.1.332).
 */
function processName(exePath, comm) {
    const exeName = exePath ? basename(exePath) : '';
    return exeName && !VERSION_LIKE_NAME.test(exeName) ? exeName : comm;
}

/**
 * Maps each running app's executable to its display name, using the PIDs of its windows.
 *
 * @param {ProcessSample[]} processes
 * @param {Map<number, string>} appNamesByPid
 * @returns {Map<string, string>}
 */
export function buildAppNamesByExePath(processes, appNamesByPid) {
    const appNamesByExePath = new Map();
    for (const {pid, exePath} of processes) {
        const appName = appNamesByPid.get(pid);
        if (appName && exePath && !appNamesByExePath.has(exePath))
            appNamesByExePath.set(exePath, appName);
    }
    return appNamesByExePath;
}

/**
 * Docker Desktop is the one exception to generic grouping: its VM would otherwise
 * show up as a bare "qemu-system-x86_64".
 *
 * @param {{exePath: string|null, comm: string, cmdline: string|null}} process
 * @param {Map<string, string>} appNamesByExePath
 * @returns {{key: string, label: string, showCount: boolean}}
 */
export function resolveGroup({exePath, comm, cmdline}, appNamesByExePath) {
    const name = processName(exePath, comm);
    if (isDockerProcess(exePath, name, cmdline))
        return DOCKER_GROUP;

    const appName = exePath ? appNamesByExePath.get(exePath) : undefined;
    if (appName)
        return {key: `app:${appName}`, label: appName, showCount: false};
    return {key: name, label: name, showCount: true};
}

/**
 * @param {ProcessSample[]} processes
 * @param {Map<string, string>} [appNamesByExePath]
 * @returns {ProcessGroup[]} sorted by memory, largest first
 */
export function groupProcesses(processes, appNamesByExePath = new Map()) {
    const groupsByKey = new Map();
    for (const process of processes) {
        const {key, label, showCount} = resolveGroup(process, appNamesByExePath);
        const group = groupsByKey.get(key) ?? {key, label, showCount, kib: 0, count: 0};
        group.kib += process.pssKiB;
        group.count++;
        groupsByKey.set(key, group);
    }
    return [...groupsByKey.values()].sort((first, second) => second.kib - first.kib);
}

function displayLabel(group) {
    return group.showCount && group.count > 1 ? `${group.label} (${group.count})` : group.label;
}

/**
 * Others = used RAM minus the top groups, so the rows add up to the used total.
 * PSS and MemAvailable are not the same measure, hence the floor at zero.
 *
 * @param {ProcessGroup[]} groups sorted by memory, largest first
 * @param {number} usedKiB
 * @param {number} [topCount]
 * @returns {{top: Array<{label: string, kib: number}>, othersKiB: number}}
 */
export function buildRanking(groups, usedKiB, topCount = DEFAULT_TOP_COUNT) {
    const top = groups.slice(0, topCount).map(group => ({label: displayLabel(group), kib: group.kib}));
    const topKiB = top.reduce((sum, row) => sum + row.kib, 0);
    return {top, othersKiB: Math.max(0, usedKiB - topKiB)};
}

function formatDecimal(value) {
    return value.toFixed(1).replace('.', ',');
}

/**
 * @param {number} kib
 * @returns {string} e.g. "0 B", "412 MiB", "2,6 GiB"
 */
export function formatSize(kib) {
    if (kib <= 0)
        return '0 B';
    const roundedMiB = Math.round(kib / KIB_PER_MIB);
    if (roundedMiB < KIB_PER_GIB / KIB_PER_MIB)
        return `${roundedMiB} MiB`;
    return `${formatDecimal(kib / KIB_PER_GIB)} GiB`;
}

/**
 * @param {number} part
 * @param {number} total
 * @returns {string} e.g. "18,4%"
 */
export function formatPercent(part, total) {
    const percent = total > 0 ? (part / total) * 100 : 0;
    return `${formatDecimal(percent)}%`;
}
