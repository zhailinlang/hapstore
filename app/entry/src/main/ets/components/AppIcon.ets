import { AppInfo, EMPTY_APP } from '../model/AppInfo';
import { Theme } from '../common/constants/ThemeConstants';

/** 无图标时的兜底色板（与蓝白主题协调，深浅接近，白色字都压得住）。 */
const FALLBACK_COLORS: string[] = [
  '#2F6BFF', '#3E8EFA', '#00A6A6', '#5B8FF9', '#7A6BF0',
  '#E8684A', '#F5A623', '#52A927', '#13A8C2', '#8B5CF6'
];

/** 名字 → 稳定色，保证同一个应用每次进来颜色一致。 */
function hashColor(name: string): string {
  let h: number = 0;
  const s: string = name ?? '';
  for (let i = 0; i < s.length; i++) {
    h = (h * 31 + s.charCodeAt(i)) % 1000003;
  }
  return FALLBACK_COLORS[h % FALLBACK_COLORS.length];
}

/**
 * 应用图标。
 *
 * iconUrl 由同步服务生成，是 `data:image/png;base64,...` 的内嵌字符串
 * （不走网络，所以不受 raw.githubusercontent.com 国内可达性影响）。
 * 抓不到图标时退回首字母色块。
 *
 * 用 @Component + @Prop 而不是全局 @Builder：@Builder 按值传参是快照，
 * 快照更新后父组件换新对象，子组件仍读旧值。图标跟着应用一起变，必须响应式。
 */
@Component
export struct AppIconView {
  @Prop app: AppInfo = EMPTY_APP;
  /** 注意不能叫 size：与 CustomComponent 内置的 size() 属性方法冲突。 */
  @Prop iconSize: number = 48;
  @Prop iconRadius: number = 12;

  build() {
    if ((this.app.iconUrl ?? '').length > 0) {
      Image(this.app.iconUrl)
        .width(this.iconSize)
        .height(this.iconSize)
        .borderRadius(this.iconRadius)
        .objectFit(ImageFit.Cover)
        .backgroundColor(Theme.iconBg)
        .draggable(false)
    } else {
      Text((this.app.name ?? '?').substring(0, 1))
        .width(this.iconSize)
        .height(this.iconSize)
        .borderRadius(this.iconRadius)
        .fontSize(this.iconSize * 0.45)
        .fontColor(Color.White)
        .fontWeight(FontWeight.Medium)
        .textAlign(TextAlign.Center)
        .backgroundColor(hashColor(this.app.name ?? ''))
    }
  }
}
