import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GObject from 'gi://GObject';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

import {buildAppNamesByExePath, buildRanking, formatPercent, formatSize, groupProcesses} from './memory.js';
import {isCancelled, readSnapshot} from './procReader.js';

const LOADING_TEXT = 'Carregando…';
const ERROR_TEXT = 'Não foi possível ler a memória';
const OTHERS_LABEL = 'Outros';

function readRunningAppNamesByPid() {
    const appNamesByPid = new Map();
    for (const app of Shell.AppSystem.get_default().get_running()) {
        for (const pid of app.get_pids())
            appNamesByPid.set(pid, app.get_name());
    }
    return appNamesByPid;
}

const ScouterIndicator = GObject.registerClass(
class ScouterIndicator extends PanelMenu.Button {
    _init(iconPath) {
        super._init(0.0, 'Scouter');
        this._readGeneration = 0;
        this._cancellable = null;

        this.add_child(new St.Icon({
            gicon: Gio.icon_new_for_string(iconPath),
            style_class: 'system-status-icon',
        }));

        // PopupMenu.open() refuses to open an empty menu, so it always holds at least one item.
        this._showMessage(LOADING_TEXT);
        this.menu.connectObject('open-state-changed', (_menu, isOpen) => {
            if (isOpen)
                this._refresh();
            else
                this._stopReading();
        }, this);
    }

    async _refresh() {
        this._stopReading();
        this._showMessage(LOADING_TEXT);
        const readGeneration = this._readGeneration;
        const cancellable = new Gio.Cancellable();
        this._cancellable = cancellable;

        try {
            const snapshot = await readSnapshot(cancellable);
            if (readGeneration === this._readGeneration)
                this._renderSnapshot(snapshot);
        } catch (error) {
            if (isCancelled(error) || readGeneration !== this._readGeneration)
                return;
            console.error('[scouter] falha ao ler a memoria', error);
            this._showMessage(ERROR_TEXT);
        } finally {
            if (this._cancellable === cancellable)
                this._cancellable = null;
        }
    }

    _stopReading() {
        this._readGeneration++;
        this._cancellable?.cancel();
        this._cancellable = null;
    }

    _showMessage(text) {
        this.menu.removeAll();
        const item = new PopupMenu.PopupMenuItem(text, {reactive: false, can_focus: false});
        this.menu.addMenuItem(item);
    }

    _renderSnapshot({meminfo, processes}) {
        const usedKiB = meminfo.totalKiB - meminfo.availableKiB;
        const swapUsedKiB = meminfo.swapTotalKiB - meminfo.swapFreeKiB;
        const appNamesByExePath = buildAppNamesByExePath(processes, readRunningAppNamesByPid());
        const {top, othersKiB} = buildRanking(groupProcesses(processes, appNamesByExePath), usedKiB);

        this.menu.removeAll();
        this._addSummaryRow('RAM',
            `${formatSize(usedKiB)} / ${formatSize(meminfo.totalKiB)}`,
            formatPercent(usedKiB, meminfo.totalKiB));
        this._addSummaryRow('Swap', `${formatSize(swapUsedKiB)} / ${formatSize(meminfo.swapTotalKiB)}`, '');
        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        for (const row of top)
            this._addRankingRow(row.label, row.kib, meminfo.totalKiB);
        this._addRankingRow(OTHERS_LABEL, othersKiB, meminfo.totalKiB, 'scouter-others');
    }

    _addSummaryRow(title, usage, percent) {
        this._addRow([
            {text: title, styleClass: 'scouter-summary-title'},
            {text: usage, styleClass: 'scouter-summary-usage', expand: true},
            {text: percent, styleClass: 'scouter-percent'},
        ]);
    }

    _addRankingRow(label, kib, totalKiB, extraStyleClass = '') {
        this._addRow([
            {text: label, styleClass: `scouter-name ${extraStyleClass}`, expand: true},
            {text: formatPercent(kib, totalKiB), styleClass: 'scouter-percent'},
            {text: formatSize(kib), styleClass: 'scouter-size'},
        ]);
    }

    _addRow(columns) {
        const item = new PopupMenu.PopupBaseMenuItem({reactive: false, can_focus: false});
        for (const {text, styleClass, expand = false} of columns) {
            item.add_child(new St.Label({
                text,
                style_class: styleClass,
                x_expand: expand,
                y_align: Clutter.ActorAlign.CENTER,
            }));
        }
        this.menu.addMenuItem(item);
    }

    destroy() {
        this._stopReading();
        super.destroy();
    }
});

export default class ScouterExtension extends Extension {
    enable() {
        this._indicator = new ScouterIndicator(`${this.path}/icons/scouter-symbolic.svg`);
        Main.panel.addToStatusArea(this.uuid, this._indicator);
    }

    disable() {
        this._indicator?.destroy();
        this._indicator = null;
    }
}
