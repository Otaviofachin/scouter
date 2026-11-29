import {assertEqual, finish} from './assert.js';
import {
    parseMeminfo,
    parsePssKiB,
    resolveGroup,
    groupProcesses,
    buildAppNamesByExePath,
    buildRanking,
    formatSize,
    formatPercent,
} from '../scouter@otaviofachin/memory.js';

const meminfoSample = [
    'MemTotal:       14680064 kB',
    'MemFree:         3000000 kB',
    'MemAvailable:    9123456 kB',
    'SwapTotal:       4194304 kB',
    'SwapFree:        4194304 kB',
].join('\n');

assertEqual(parseMeminfo(meminfoSample), {
    totalKiB: 14680064,
    availableKiB: 9123456,
    swapTotalKiB: 4194304,
    swapFreeKiB: 4194304,
}, 'parseMeminfo le os quatro campos');
assertEqual(parseMeminfo('MemTotal: 10 kB'),
    {totalKiB: 10, availableKiB: 0, swapTotalKiB: 0, swapFreeKiB: 0},
    'parseMeminfo usa 0 para campo ausente');
assertEqual(parseMeminfo('constructor: 5 kB\nMemTotal: 10 kB'),
    {totalKiB: 10, availableKiB: 0, swapTotalKiB: 0, swapFreeKiB: 0}, 'parseMeminfo ignora chave herdada do objeto');

assertEqual(parsePssKiB('Rss: 100 kB\nPss: 42 kB\nPss_Anon: 7 kB\n'), 42, 'parsePssKiB le a linha Pss');
assertEqual(parsePssKiB('Rss: 100 kB\n'), null, 'parsePssKiB sem Pss devolve null');

const noApps = new Map();
const group = (process, appNamesByExePath = noApps) =>
    resolveGroup({exePath: null, comm: '', cmdline: null, ...process}, appNamesByExePath);
const chromeAppNames = new Map([['/opt/google/chrome/chrome', 'Google Chrome']]);

assertEqual(group({exePath: '/opt/google/chrome/chrome', comm: 'chrome'}, chromeAppNames),
    {key: 'app:Google Chrome', label: 'Google Chrome', showCount: false}, 'executavel de app aberto usa o nome do app');
assertEqual(group({exePath: '/usr/bin/node', comm: 'node'}),
    {key: 'node', label: 'node', showCount: true}, 'processo sem app usa o nome do executavel e mostra contador');
assertEqual(group({exePath: null, comm: 'kworker'}).label, 'kworker', 'sem exe usa o comm');
assertEqual(group({exePath: '/home/user/.local/share/claude/versions/2.1.332', comm: 'claude'}).label,
    'claude', 'executavel com nome de versao usa o comm');
assertEqual(group({exePath: '/usr/lib/app/libexec (deleted)', comm: 'x'}).label, 'libexec (deleted)',
    'nome comum nao e confundido com versao');

assertEqual(group({comm: 'com.docker.back'}), {key: 'docker', label: 'Docker', showCount: false}, 'com.docker.* vira Docker');
assertEqual(group({exePath: '/opt/docker-desktop/Docker Desktop', comm: 'Docker Desktop'},
    new Map([['/opt/docker-desktop/Docker Desktop', 'Docker Desktop']])).key, 'docker', 'Docker Desktop vira Docker');
assertEqual(group({
    exePath: '/usr/bin/qemu-system-x86_64',
    cmdline: '/usr/bin/qemu-system-x86_64 -kernel /opt/docker-desktop/linuxkit/kernel',
}).key, 'docker', 'VM do Docker Desktop vira Docker');
assertEqual(group({exePath: '/usr/bin/qemu-system-x86_64', cmdline: 'qemu-system-x86_64 -hda disk.img'}).key,
    'qemu-system-x86_64', 'qemu fora do Docker fica com o proprio nome');

assertEqual(
    [...buildAppNamesByExePath(
        [
            {pid: 10, exePath: '/opt/google/chrome/chrome', comm: 'chrome', cmdline: null, pssKiB: 1},
            {pid: 11, exePath: '/opt/google/chrome/chrome', comm: 'chrome', cmdline: null, pssKiB: 1},
            {pid: 20, exePath: '/usr/bin/zed-editor', comm: 'zed-editor', cmdline: null, pssKiB: 1},
            {pid: 30, exePath: null, comm: 'sem-exe', cmdline: null, pssKiB: 1},
        ],
        new Map([[10, 'Google Chrome'], [20, 'Zed'], [30, 'Sem Exe'], [99, 'Fechou']]),
    )],
    [['/opt/google/chrome/chrome', 'Google Chrome'], ['/usr/bin/zed-editor', 'Zed']],
    'buildAppNamesByExePath liga o executavel da janela ao nome do app');

const sampleProcess = (exePath, comm, pssKiB) => ({pid: 1, exePath, comm, cmdline: null, pssKiB});
assertEqual(
    groupProcesses([
        sampleProcess('/opt/google/chrome/chrome', 'chrome', 100),
        sampleProcess('/home/u/.local/share/claude/versions/2.1.330', 'claude', 50),
        sampleProcess('/opt/google/chrome/chrome', 'chrome', 200),
        sampleProcess('/home/u/.local/share/claude/versions/2.1.332', 'claude', 50),
        sampleProcess('/opt/google/chrome/chrome', 'chrome', 300),
    ], chromeAppNames).map(({key, kib, count}) => ({key, kib, count})),
    [{key: 'app:Google Chrome', kib: 600, count: 3}, {key: 'claude', kib: 100, count: 2}],
    'groupProcesses soma por grupo (inclusive versoes diferentes do claude) e ordena');

const makeGroup = (key, kib, count = 1, showCount = false) => ({key, label: key, showCount, kib, count});
const sevenGroups = [
    makeGroup('a', 700), makeGroup('b', 600), makeGroup('claude', 500, 2, true),
    makeGroup('d', 400), makeGroup('e', 300), makeGroup('f', 200), makeGroup('g', 100),
];
const sevenGroupsSum = 2800;
assertEqual(buildRanking(sevenGroups, sevenGroupsSum + 1000), {
    top: [
        {label: 'a', kib: 700}, {label: 'b', kib: 600}, {label: 'claude (2)', kib: 500},
        {label: 'd', kib: 400}, {label: 'e', kib: 300},
    ],
    othersKiB: 200 + 100 + 1000,
}, 'buildRanking pega o top 5 e o resto vira Outros');
assertEqual(buildRanking(sevenGroups, 1000).othersKiB, 0, 'Outros nunca fica negativo');
assertEqual(buildRanking([makeGroup('solo', 50, 1, true)], 50).top[0].label, 'solo', 'contador some com 1 processo');
assertEqual(buildRanking([makeGroup('a', 10), makeGroup('b', 5)], 100),
    {top: [{label: 'a', kib: 10}, {label: 'b', kib: 5}], othersKiB: 85}, 'menos de 5 grupos');

assertEqual(formatSize(0), '0 B', 'formatSize zero');
assertEqual(formatSize(421888), '412 MiB', 'formatSize em MiB');
assertEqual(formatSize(2726297), '2,6 GiB', 'formatSize em GiB');
assertEqual(formatSize(14680064), '14,0 GiB', 'formatSize total');
assertEqual(formatSize(1048570), '1,0 GiB', 'formatSize nao mostra 1024 MiB na borda do GiB');
assertEqual(formatPercent(1, 8), '12,5%', 'formatPercent');
assertEqual(formatPercent(5, 0), '0,0%', 'formatPercent com total zero');

finish();
