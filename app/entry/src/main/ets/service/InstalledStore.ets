import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppInfo, appReleases } from '../model/AppInfo';
import { DownloadRecord } from '../model/DownloadRecord';
import { HLog } from '../common/HLog';

const STORE_FILE: string = 'installed.json';

/** 一个「用户下载过」的应用及其版本。 */
export interface InstalledEntry {
  appId: string;
  appName: string;
  /** 用户下载过的最高版本 tag */
  tag: string;
  /** 最近一次下载时间，列表按它倒序 */
  lastDownloadAt: number;
  /** 累计下载次数 */
  count: number;
}

/** 一条「下载过的应用有新版」的提醒。 */
export interface UpdateNotice {
  appId: string;
  appName: string;
  installedTag: string;
  latestTag: string;
  /** 远端快照里这个应用的图标，列表页要用 */
  iconUrl: string;
  /** 远端快照里最新版的发布日期 */
  publishedAt: string;
  lastDownloadAt: number;
}

/**
 * 「用户下载过哪些应用、什么版本」的本地清单。
 *
 * 为什么不直接用下载历史（DownloadStore）：
 * - 下载历史上限 100 条，活跃用户会被挤掉，清历史就等于丢掉更新追踪；
 * - 用户在别处下载/重签安装的应用也该能追踪，所以清单与下载历史解耦，
 *   清空下载记录不影响它。
 *
 * 系统不允许三方应用查询设备上已装应用的版本（实测 getBundleInfoSync 恒 201），
 * 所以「已装」的定义就是「用户在本 App 里下载过」。
 */
export class InstalledStore {
  private context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  list(): InstalledEntry[] {
    const all: InstalledEntry[] = this.read();
    all.sort((a: InstalledEntry, b: InstalledEntry) => b.lastDownloadAt - a.lastDownloadAt);
    return all;
  }

  find(appId: string): InstalledEntry | null {
    const all: InstalledEntry[] = this.read();
    for (let i = 0; i < all.length; i++) {
      if (all[i].appId === appId) {
        return all[i];
      }
    }
    return null;
  }

  /**
   * 记一笔下载。同一应用保留版本号更高的那条 —— 用户可能先下了旧版又下新版，
   * 不能因为后者晚到就把版本记低了。
   */
  record(appId: string, appName: string, tag: string, at: number): void {
    if (appId.length === 0 || tag.length === 0) {
      return;
    }
    const all: InstalledEntry[] = this.read();
    let hit: boolean = false;
    for (let i = 0; i < all.length; i++) {
      const cur: InstalledEntry = all[i];
      if (cur.appId !== appId) {
        continue;
      }
      hit = true;
      cur.appName = appName.length > 0 ? appName : cur.appName;
      cur.lastDownloadAt = at;
      cur.count = (cur.count ?? 0) + 1;
      // 版本号比较：数值段逐段比，比不出来就按「新的覆盖旧的」
      if (compareTags(tag, cur.tag) >= 0) {
        cur.tag = tag;
      }
      all[i] = cur;
      break;
    }
    if (!hit) {
      const entry: InstalledEntry = {
        appId: appId,
        appName: appName,
        tag: tag,
        lastDownloadAt: at,
        count: 1
      };
      all.push(entry);
    }
    this.write(all);
  }

  /** 从下载历史补齐清单。启动时调一次，老用户升级上来就能立刻享受提醒。 */
  backfillFrom(records: DownloadRecord[]): number {
    let added: number = 0;
    for (let i = 0; i < records.length; i++) {
      const rec: DownloadRecord = records[i];
      const appId: string = rec.appId ?? '';
      const tag: string = rec.tag ?? '';
      if (appId.length === 0 || tag.length === 0) {
        continue;
      }
      // 只补不存在的，避免把用户手动移除的条目又塞回来
      if (this.find(appId) === null) {
        this.record(appId, rec.appName ?? '', tag, rec.finishedAt > 0 ? rec.finishedAt : rec.startedAt);
        added++;
      }
    }
    if (added > 0) {
      HLog.i(`已装清单从下载历史补齐 ${added} 条`);
    }
    return added;
  }

  /** 用户不想再看到这个应用的更新提醒时移除。 */
  remove(appId: string): void {
    const all: InstalledEntry[] = this.read();
    const next: InstalledEntry[] = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].appId !== appId) {
        next.push(all[i]);
      }
    }
    this.write(next);
  }

  clearAll(): void {
    this.write([]);
  }

  /**
   * 拿清单比对当前快照，找出有新版本的应用。
   *
   * 只有快照里还存在的应用才提醒 —— 应用已被上游删除时提示「有新版」是噪音。
   */
  findUpdates(apps: AppInfo[]): UpdateNotice[] {
    const entries: InstalledEntry[] = this.list();
    const out: UpdateNotice[] = [];
    for (let i = 0; i < entries.length; i++) {
      const en: InstalledEntry = entries[i];
      const app: AppInfo | null = findApp(apps, en.appId);
      if (app === null) {
        continue;
      }
      const rels = appReleases(app);
      if (rels.length === 0) {
        continue;
      }
      const latest: string = rels[0].tag ?? '';
      if (latest.length === 0 || latest === en.tag) {
        continue;
      }
      // 版本号确实更高的才提示，避免快照里 tag 命名变体造成的假更新
      if (compareTags(latest, en.tag) <= 0) {
        continue;
      }
      const notice: UpdateNotice = {
        appId: en.appId,
        appName: app.name ?? en.appName,
        installedTag: en.tag,
        latestTag: latest,
        iconUrl: app.iconUrl ?? '',
        publishedAt: rels[0].publishedAt ?? '',
        lastDownloadAt: en.lastDownloadAt
      };
      out.push(notice);
    }
    // 有新版的排前面，按发布日期倒序；没日期的沉底
    out.sort((a: UpdateNotice, b: UpdateNotice) => {
      if (a.publishedAt === b.publishedAt) {
        return b.lastDownloadAt - a.lastDownloadAt;
      }
      if (a.publishedAt.length === 0) {
        return 1;
      }
      if (b.publishedAt.length === 0) {
        return -1;
      }
      return a.publishedAt < b.publishedAt ? 1 : -1;
    });
    return out;
  }

  private path(): string {
    return `${this.context.filesDir}/${STORE_FILE}`;
  }

  private read(): InstalledEntry[] {
    try {
      if (!fileIo.accessSync(this.path())) {
        return [];
      }
      const file: fileIo.File = fileIo.openSync(this.path(), fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = fileIo.statSync(this.statPath());
      const buf: ArrayBuffer = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, buf);
      fileIo.closeSync(file);
      const decoder: util.TextDecoder = new util.TextDecoder('utf-8');
      const text: string = decoder.decodeToString(new Uint8Array(buf));
      const parsed: InstalledEntry[] = JSON.parse(text) as InstalledEntry[];
      const out: InstalledEntry[] = [];
      for (let i = 0; i < parsed.length; i++) {
        const raw: InstalledEntry = parsed[i];
        if (raw === null || raw === undefined || (raw.appId ?? '').length === 0) {
          continue;
        }
        const entry: InstalledEntry = {
          appId: raw.appId,
          appName: raw.appName ?? '',
          tag: raw.tag ?? '',
          lastDownloadAt: raw.lastDownloadAt ?? 0,
          count: raw.count ?? 1
        };
        out.push(entry);
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  private statPath(): string {
    return this.path();
  }

  private write(list: InstalledEntry[]): void {
    try {
      const file: fileIo.File = fileIo.openSync(this.path(),
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, JSON.stringify(list));
      fileIo.closeSync(file);
    } catch (e) {
      // 写失败只影响提醒，不影响下载与浏览
      HLog.w(`已装清单写入失败：${(e as Error).message}`);
    }
  }
}

function findApp(apps: AppInfo[], appId: string): AppInfo | null {
  for (let i = 0; i < apps.length; i++) {
    if (apps[i].id === appId) {
      return apps[i];
    }
  }
  return null;
}

/**
 * 比较两个版本 tag。
 *
 * tag 形态很杂：v1.2.3、1.2.3.20251201、v2.0-beta、release-1.4。
 * 抽出所有数字段逐段比；尾部缺的段按 0 补齐，
 * 所以 v1.2 与 v1.2.0 视为同一版本（不误报更新）。
 * 都比不出来返回 0，调用方按「不提示」处理 —— 宁可漏报不误报。
 */
export function compareTags(a: string, b: string): number {
  if (a === b) {
    return 0;
  }
  const na: number[] = numbersOf(a);
  const nb: number[] = numbersOf(b);
  const len: number = Math.max(na.length, nb.length);
  for (let i = 0; i < len; i++) {
    const x: number = i < na.length ? na[i] : 0;
    const y: number = i < nb.length ? nb[i] : 0;
    if (x !== y) {
      return x > y ? 1 : -1;
    }
  }
  return 0;
}

function numbersOf(tag: string): number[] {
  const out: number[] = [];
  let cur: string = '';
  for (let i = 0; i < tag.length; i++) {
    const c: string = tag.charAt(i);
    if (c >= '0' && c <= '9') {
      cur += c;
    } else {
      if (cur.length > 0) {
        out.push(Number(cur));
        cur = '';
      }
    }
  }
  if (cur.length > 0) {
    out.push(Number(cur));
  }
  return out;
}
