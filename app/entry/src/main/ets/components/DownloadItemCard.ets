import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { promptAction, router } from '@kit.ArkUI';
import { formatSize } from '../model/AppInfo';
import { DownloadItem, DL_DONE, DL_DOWNLOADING, DL_FAILED, DL_PAUSED } from '../model/DownloadRecord';
import { uriDisplayName } from '../model/SettingsData';
import { DownloadService } from '../service/DownloadService';
import { DownloadStore } from '../service/DownloadStore';
import { HandOffResult, InstallerBridge } from '../service/InstallerBridge';
import { MirrorService } from '../service/MirrorService';
import { UpdateNotice } from '../service/InstalledStore';
import { Theme } from '../common/constants/ThemeConstants';

const EMPTY_ITEM: DownloadItem = {
  tid: '',
  appId: '',
  appName: '',
  assetName: '',
  tag: '',
  url: '',
  size: 0,
  status: '',
  saveUri: '',
  fileName: '',
  localPath: '',
  finalUrl: '',
  errCode: 0,
  errMsg: '',
  via: '',
  startedAt: 0,
  finishedAt: 0,
  processed: 0,
  percent: 0,
  stateText: '',
  alive: false,
  sysState: 0
};

const EMPTY_NOTICE: UpdateNotice = {
  appId: '',
  appName: '',
  installedTag: '',
  latestTag: '',
  iconUrl: '',
  publishedAt: '',
  lastDownloadAt: 0
};

/**
 * 一条下载记录。
 *
 * 做成 @Component 而不是 @Builder：@Builder 按值传参是快照，状态变化后内部不刷新，
 * 之前筛选 chip 不亮就是栽在这。列表项要跟着进度实时变，必须用 @Prop。
 */
@Component
export struct DownloadItemCard {
  @Prop item: DownloadItem = EMPTY_ITEM;
  /** 这个应用在快照里已有新版本时带上，渲染成一行「有新版」提醒 */
  @Prop notice: UpdateNotice = EMPTY_NOTICE;
  onChanged: () => void = () => {};
  onOpenApp: (appId: string) => void = (): void => {};

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.item.appName.length > 0 ? this.item.appName : this.item.fileName)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.textMain)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.item.stateText)
          .fontSize(11)
          .fontColor(this.statusColor())
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(4)
          .backgroundColor(this.statusBg())
          .flexShrink(0)
      }
      .width('100%')

      Text(`${this.item.tag.length > 0 ? this.item.tag : '未知版本'} · ${this.item.assetName}`)
        .fontSize(12)
        .fontColor(Theme.textSub)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      // 这条记录所属的应用在快照里已有新版 —— 下载记录与更新提醒合在一张卡片里
      if (this.notice.appId.length > 0) {
        Row({ space: 8 }) {
          Column({ space: 1 }) {
            Text('有新版本')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Theme.danger)
              .width('100%')
            // 只强调「有新版本」，旧版本号弱化成灰色：两个版本号同权重会分散注意力
            Text(`${this.notice.installedTag} → ${this.notice.latestTag}`)
              .fontSize(11)
              .fontColor(Theme.textSub)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('去下载')
            .fontSize(12)
            .fontColor(Theme.primary)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(14)
            .backgroundColor(Theme.primaryLight)
            .flexShrink(0)
        }
        .width('100%')
        .padding(10)
        .borderRadius(8)
        .backgroundColor(Theme.dangerBg)
        .onClick(() => {
          this.onOpenApp(this.notice.appId);
        })
      }

      Row({ space: 10 }) {
        Text(formatSize(this.item.size))
          .fontSize(12)
          .fontColor(Theme.textSub)
        if ((this.item.status === DL_DOWNLOADING || this.item.status === DL_PAUSED) &&
          this.item.percent > 0) {
          Text(`${this.item.percent}%`)
            .fontSize(12)
            .fontColor(Theme.primary)
        }
        if (this.item.via.length > 0) {
          Text(this.item.via)
            .fontSize(11)
            .fontColor(Theme.textSub)
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(4)
            .backgroundColor(Theme.chipBg)
        }
      }
      .width('100%')

      if (this.item.status === DL_DOWNLOADING || this.item.status === DL_PAUSED) {
        Progress({ value: this.item.percent, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(4)
          .color(Theme.primary)
      }

      if (this.item.status === DL_FAILED && this.item.errMsg.length > 0) {
        Column({ space: 2 }) {
          Text(this.item.errMsg)
            .fontSize(12)
            .fontColor(Theme.danger)
            .width('100%')
          Text(this.item.finalUrl)
            .fontSize(11)
            .fontColor(Theme.textSub)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .onClick(() => {
              this.copy(this.item.finalUrl);
            })
        }
        .width('100%')
      }

      // 主操作区：一张卡片最多 2 个按钮（1 主 + 1 更多），其余收进「更多」菜单。
      // 之前 6 个 chip 平铺、样式完全一致，用户判断不出哪个是主路径。
      Row({ space: 8 }) {
        if (this.primaryAction().length > 0) {
          Text(this.primaryAction())
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.white)
            .padding({ left: 18, right: 18, top: 7, bottom: 7 })
            .borderRadius(16)
            .backgroundColor(Theme.primary)
            .onClick(() => {
              this.act(this.primaryActionId());
            })
        }
        Text('更多')
          .fontSize(13)
          .fontColor(Theme.primary)
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .borderRadius(16)
          .backgroundColor(Theme.primaryLight)
          .bindMenu(this.moreMenu())
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .borderRadius(Theme.radius)
    .backgroundColor(Theme.card)
  }

  /** 当前状态下的主操作文案；空串表示没有主操作（只有「更多」）。 */
  private primaryAction(): string {
    if (this.item.alive && this.item.status === DL_DOWNLOADING) {
      return '暂停';
    }
    if (this.item.alive && this.item.status === DL_PAUSED) {
      return '继续';
    }
    if (this.item.status === DL_FAILED || (!this.item.alive && this.item.status === 'canceled')) {
      return '重试';
    }
    if (this.item.status === DL_DONE) {
      return '装机';
    }
    return '';
  }

  private primaryActionId(): string {
    if (this.item.alive && this.item.status === DL_DOWNLOADING) {
      return 'pause';
    }
    if (this.item.alive && this.item.status === DL_PAUSED) {
      return 'resume';
    }
    if (this.item.status === DL_FAILED || (!this.item.alive && this.item.status === 'canceled')) {
      return 'retry';
    }
    return 'install';
  }

  /** 「更多」菜单内容：低频操作与破坏性操作都收在这里。 */
  private moreMenu(): MenuElement[] {
    const items: MenuElement[] = [];
    if (this.item.alive && (this.item.status === DL_DOWNLOADING || this.item.status === DL_PAUSED)) {
      items.push({ value: '取消下载', action: () => { this.act('cancel'); } });
    }
    if (this.item.status === DL_DONE) {
      items.push({ value: '安装引导', action: () => { this.act('guide'); } });
    }
    if (this.item.status === DL_DONE && this.item.localPath.length > 0) {
      items.push({ value: '另存为', action: () => { this.act('export'); } });
      items.push({ value: '复制链接', action: () => { this.act('copy'); } });
      items.push({ value: '删除本地文件', action: () => { this.confirm('purge'); } });
    } else {
      items.push({ value: '复制链接', action: () => { this.act('copy'); } });
    }
    items.push({ value: '删除记录', action: () => { this.confirm('remove'); } });
    return items;
  }

  /** 破坏性操作先确认，避免误触丢文件。 */
  private confirm(action: string): void {
    const isRemove: boolean = action === 'remove';
    promptAction.showDialog({
      title: isRemove ? '删除这条记录？' : '删除本地文件？',
      message: isRemove ? '下载记录会被移除，已保存到手机里的安装包不受影响。' :
        'App 内的沙箱副本会被删除，已保存到手机里的安装包不受影响。',
      buttons: [
        { text: '取消', color: '#8A8F99' },
        { text: '删除', color: '#D93026' }
      ]
    }).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index === 1) {
        this.act(action);
      }
    }).catch(() => {
      // 用户点遮罩关闭，什么都不做
    });
  }

  private async act(action: string): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const service: DownloadService = DownloadService.shared(ctx);
    try {
      if (action === 'pause') {
        await service.pause(this.item.tid);
      } else if (action === 'resume') {
        await service.resume(this.item.tid);
      } else if (action === 'cancel') {
        await service.cancel(this.item.tid);
        promptAction.showToast({ message: '已取消' });
      } else if (action === 'retry') {
        await service.retry(this.item.tid);
        promptAction.showToast({ message: '已重新发起下载' });
      } else if (action === 'install') {
        const r: HandOffResult =
          await InstallerBridge.handOff(ctx, this.item.localPath, this.item.saveUri);
        promptAction.showToast({ message: InstallerBridge.messageOf(r) });
        if (r === 'missing') {
          router.pushUrl({
            url: 'pages/InstallGuidePage',
            params: {
              fileName: this.item.fileName,
              saveUri: this.item.saveUri,
              localPath: this.item.localPath,
              needInstaller: '1'
            }
          });
        }
        return;
      } else if (action === 'guide') {
        router.pushUrl({
          url: 'pages/InstallGuidePage',
          params: {
            fileName: this.item.saveUri.length > 0 ? uriDisplayName(this.item.saveUri) : this.item.fileName,
            saveUri: this.item.saveUri,
            localPath: this.item.localPath
          }
        });
        return;
      } else if (action === 'export') {
        const ok: boolean = await service.exportAgain(this.item.tid, this.item.appName);
        promptAction.showToast({ message: ok ? '已保存' : '已取消保存' });
      } else if (action === 'purge') {
        service.deleteLocalFile(this.item.tid);
        promptAction.showToast({ message: '沙箱副本已删除' });
      } else if (action === 'copy') {
        this.copy(MirrorService.apply(this.item.url));
        return;
      } else if (action === 'remove') {
        // 还在跑的先停掉系统任务，再删记录；终态直接删
        if (this.item.alive) {
          service.cancel(this.item.tid).catch(() => {
            // 停不掉也照样删记录
          });
        }
        new DownloadStore(ctx).remove(this.item.tid);
        promptAction.showToast({ message: '记录已删除' });
      }
    } catch (e) {
      const err: Error = e as Error;
      promptAction.showToast({ message: err.message ?? '操作失败' });
    }
    this.onChanged();
  }

  private copy(url: string): void {
    const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
    const data: pasteboard.PasteData =
      pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url);
    board.setData(data).then(() => {
      promptAction.showToast({ message: '下载链接已复制' });
    }).catch(() => {
      promptAction.showToast({ message: '复制失败' });
    });
  }

  private statusColor(): ResourceColor {
    if (this.item.status === DL_DONE) {
      return Theme.success;
    }
    if (this.item.status === DL_FAILED) {
      return Theme.danger;
    }
    if (this.item.status === DL_DOWNLOADING) {
      return Theme.primary;
    }
    return Theme.textSub;
  }

  private statusBg(): ResourceColor {
    if (this.item.status === DL_DONE) {
      return Theme.successBg;
    }
    if (this.item.status === DL_FAILED) {
      return Theme.dangerBg;
    }
    if (this.item.status === DL_DOWNLOADING) {
      return Theme.primaryLight;
    }
    return Theme.chipBg;
  }
}
