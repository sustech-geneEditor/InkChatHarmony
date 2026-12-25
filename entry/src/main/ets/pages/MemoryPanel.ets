import { MemoryScope, Note, matchesNote, characterCount } from '../core/MemoryPolicy';

@Component
export struct MemoryPanel {
  @Prop scope: MemoryScope;
  @Prop ready: boolean;
  @Prop paused: boolean;
  @Prop errorText: string;
  @Prop initialQuery: string;
  onExplore: (view: string, id: string) => void = () => {};
  onSummarize: (value: boolean) => void = () => {};
  onClose: () => void = () => {};
  onToggle: (enabled: boolean, auto: boolean) => void = () => {};
  onWrite: (text: string, id: string) => Promise<string> = () => Promise.resolve('');
  onPin: (id: string) => void = () => {};
  onRemove: (id: string, fresh: boolean) => void = () => {};
  @State private query: string = '';
  @State private editing: boolean = false;
  @State private editID: string = '';
  @State private text: string = '';
  @State private issue: string = '';
  @State private fresh: boolean = false;
  @State private feedback: string = '';
  @State private shown: number = 20;

  aboutToAppear(): void {
    this.query = this.initialQuery;
  }

  private edit(id: string, text: string): void {
    this.editID = id;
    this.text = text;
    this.issue = '';
    this.editing = true;
    this.feedback = '';
  }

  private async save(): Promise<void> {
    this.issue = await this.onWrite(this.text.trim(), this.editID);
    if (!this.issue) {
      this.editing = false;
      this.text = '';
      this.query = '';
      this.feedback = '已更新保存的记忆';
    }
  }

  private remove(id: string): void {
    this.getUIContext().showAlertDialog({
      title: id ? '删除这条记忆？' : '清空当前服务的所有记忆？',
      message: '删除后无法恢复。原聊天中的内容仍然保留，继续旧对话时可能再次发送。' +
        (this.fresh ? '删除后会新建空对话。' : ''),
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: id ? '删除' : '清空', fontColor: '#BB3024', action: () => {
        this.onRemove(id, this.fresh);
        this.feedback = '';
      } }
    });
  }

  private toggle(): void {
    if (this.scope.enabled && !this.paused) {
      this.onToggle(false, this.scope.automatic);
      this.feedback = '';
      return;
    }
    this.getUIContext().showAlertDialog({
      title: this.paused ? '允许当前连接使用已有记忆？' : '开启保存的记忆？',
      message: '普通对话会把选中的记忆发送给当前服务商。记忆保存在本机，可以随时编辑和删除。请确认服务地址和账号可信。' +
        (this.scope.automatic ? '会从普通新旧聊天中自动学习。智能整理开启时会将新增发言片段发送给当前模型，最多每天 3 次，可能收费。' : ''),
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '开启', action: () => this.onToggle(true, this.scope.automatic) }
    });
  }

  private visibleNotes(): Note[] {
    return this.scope.notes.filter((n: Note): boolean => matchesNote(n, this.query))
      .sort((a: Note, b: Note): number => a.pinned === b.pinned ? b.updatedAt - a.updatedAt : (a.pinned ? -1 : 1));
  }

  private subtitle(n: Note): string {
    const date = new Date(n.updatedAt);
    const label = n.source === 'manual' ? '手动' : (n.source === 'explicit' ? '你要求记住' : (n.inferred ? '跨对话习惯' : '自动'));
    return (n.pinned ? '已置顶  ·  ' : '') + label + '  ·  ' + date.getFullYear() + '年' +
      (date.getMonth() + 1) + '月' + date.getDate() + '日';
  }

  @Builder
  Option(label: string, value: boolean, enabled: boolean, action: () => void) {
    Row({ space: 12 }) {
      Text(label).fontSize(16).fontColor($r('app.color.ink')).layoutWeight(1)
      Button(value ? '已开启' : '已关闭')
        .fontSize(13).height(34).width(80)
        .fontColor(value ? $r('app.color.launch_background') : $r('app.color.ink'))
        .backgroundColor(value ? $r('app.color.ink') : $r('app.color.launch_background'))
        .enabled(enabled).accessibilityText(label + (value ? '，已开启' : '，已关闭'))
        .onClick(action)
    }.width('100%').opacity(enabled ? 1 : 0.52)
  }

  @Builder
  Editor() {
    Column({ space: 15 }) {
      Text('写下一条希望墨聊记住的偏好或事实。').fontSize(15).fontColor($r('app.color.secondary'))
      TextArea({ text: this.text, placeholder: '例如，讲算法时优先用 Python 举例' })
        .height(156).fontSize(16).fontColor($r('app.color.ink')).backgroundColor($r('app.color.surface'))
        .onChange((value: string) => { this.text = value; this.issue = ''; })
      Text(characterCount(this.text).toString() + ' / 120 字').fontSize(13).fontColor($r('app.color.secondary'))
      Text('请勿填写密码、密钥或其他敏感信息。').fontSize(14).fontColor($r('app.color.secondary'))
      if (this.issue) {
        Text(this.issue).fontSize(14).fontColor($r('app.color.warning'))
      }
      Button('保存记忆').width('100%').height(48).backgroundColor($r('app.color.ink'))
        .fontColor($r('app.color.launch_background')).onClick(() => this.save())
    }.width('100%').alignItems(HorizontalAlign.Start).padding(20)
  }

  @Builder
  Preferences() {
    Column({ space: 14 }) {
      this.Option('使用已保存的记忆', this.scope.enabled && !this.paused, this.ready, () => this.toggle())
      Divider().color($r('app.color.launch_background'))
      this.Option('自动保存新记忆', this.scope.enabled && this.scope.automatic && !this.paused,
        this.ready && this.scope.enabled && !this.paused, () => this.onToggle(true, !this.scope.automatic))
      Text('从普通新旧聊天学习偏好、习惯和项目进展，无需逐条确认。关闭后仍可手动记住。')
        .fontSize(13).lineHeight(20).fontColor($r('app.color.secondary'))
      if (this.scope.enabled && this.scope.automatic && !this.paused) {
        Divider().color($r('app.color.launch_background'))
        this.Option('智能整理', this.scope.summarize, true, () => this.onSummarize(!this.scope.summarize))
        Text('向当前模型发送新增发言片段，所有连接合计每天最多 3 次，可能收费。关闭后继续本机学习和检索。')
          .fontSize(13).lineHeight(20).fontColor($r('app.color.secondary'))
      }
    }.width('100%').padding(16).alignItems(HorizontalAlign.Start)
      .backgroundColor($r('app.color.surface')).borderRadius(18)
    if (this.paused) {
      Text('本次未沿用该地址的记忆。开启使用后才会参与聊天。')
        .fontSize(14).lineHeight(21).fontColor($r('app.color.secondary'))
    }
    if (this.ready) {
      Row({ space: 6 }) {
        this.Link('最近动态', 'recent')
        this.Link('项目与经历', 'projects')
      }.width('100%')
      Row({ space: 6 }) {
        this.Link('搜索历史记忆', 'search')
        this.Link('记忆用量', 'usage')
      }.width('100%')
    }
    Text('记忆保存在本机。普通对话会将选中的内容发给当前服务，临时聊天与联网搜索不使用记忆。')
      .fontSize(14).lineHeight(21).fontColor($r('app.color.secondary'))
  }

  @Builder
  Link(label: string, view: string) {
    Button(label).fontSize(14).layoutWeight(1).height(42).fontColor($r('app.color.ink'))
      .backgroundColor($r('app.color.surface')).onClick(() => this.onExplore(view, ''))
  }

  @Builder
  NoteRow(item: Note) {
    Column({ space: 8 }) {
      Text(item.text).fontSize(16).lineHeight(24).fontColor($r('app.color.ink')).width('100%')
      Text(this.subtitle(item)).fontSize(12).fontColor($r('app.color.secondary'))
      Row({ space: 6 }) {
        Button(item.pinned ? '取消置顶' : '置顶').fontSize(13).height(34).enabled(!this.paused)
          .backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink')).onClick(() => this.onPin(item.id))
        if (item.linked) {
          Button('依据').fontSize(13).height(34).fontColor($r('app.color.source'))
            .backgroundColor(Color.Transparent).onClick(() => this.onExplore('evidence', item.id))
        }
        Button('纠正').fontSize(13).height(34).enabled(!this.paused)
          .backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink')).onClick(() => this.edit(item.id, item.text))
        Blank()
        Button('删除').fontSize(13).height(34).backgroundColor(Color.Transparent)
          .fontColor($r('app.color.warning')).onClick(() => this.remove(item.id))
      }.width('100%')
      Divider().color($r('app.color.surface')).margin({ top: 6 })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  Library() {
    Row() {
      Text('我的画像  ' + this.scope.notes.length).fontSize(18).fontWeight(FontWeight.Medium)
        .layoutWeight(1).fontColor($r('app.color.ink'))
      Button('＋ 添加').height(36).fontSize(14).enabled(this.ready && !this.paused)
        .backgroundColor($r('app.color.ink')).fontColor($r('app.color.launch_background'))
        .onClick(() => this.edit('', ''))
    }.width('100%').margin({ top: 8 })
    if (this.feedback) {
      Text(this.feedback).fontSize(14).fontColor($r('app.color.secondary'))
    }
    if (this.scope.notes.length > 0) {
      TextInput({ text: this.query, placeholder: '搜索已保存的记忆' }).height(44)
        .backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink')).fontSize(15)
        .onChange((v: string) => { this.query = v; this.shown = 20; })
      Row() {
        Text('删除后新建对话').fontSize(14).fontColor($r('app.color.secondary')).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.fresh }).selectedColor($r('app.color.ink'))
          .accessibilityText('删除后新建对话').onChange((value: boolean) => { this.fresh = value; })
      }.width('100%')
      if (!this.visibleNotes().length) {
        Text('没找到匹配的记忆。试试更短的关键词。').fontSize(14).fontColor($r('app.color.secondary'))
      }
      ForEach(this.visibleNotes().slice(0, this.shown), (note: Note) => {
        this.NoteRow(note)
      }, (note: Note): string => note.id + '-' + note.version + '-' + this.paused)
      if (this.visibleNotes().length > this.shown) {
        Button('显示更多记忆').width('100%').height(42).backgroundColor($r('app.color.surface'))
          .fontColor($r('app.color.ink')).onClick(() => { this.shown += 20; })
      }
    } else {
      Text('还没有画像。开启自动保存后，日常聊天就能逐渐积累。')
        .fontSize(15).lineHeight(23).fontColor($r('app.color.secondary')).padding({ top: 10 })
    }
    if (this.ready && !this.query.trim()) {
      Button('清空当前账号的全部记忆').width('100%').height(44).backgroundColor($r('app.color.surface'))
        .fontColor($r('app.color.warning')).onClick(() => this.remove(''))
    }
  }

  build() {
    Column() {
      Row() {
        Text(this.editing ? (this.editID ? '编辑记忆' : '添加记忆') : '个性化')
          .fontSize(22).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink')).layoutWeight(1)
        Button(this.editing ? '取消' : '完成').height(40).backgroundColor($r('app.color.surface'))
          .fontColor($r('app.color.ink')).onClick(() => {
            if (this.editing) {
              this.editing = false;
              this.text = '';
            } else {
              this.onClose();
            }
          })
      }.width('100%').padding({ left: 20, right: 20, top: 12, bottom: 12 })
      if (this.errorText) {
        Text(this.errorText).fontSize(14).fontColor($r('app.color.warning')).padding(12)
      }
      Scroll() {
        if (this.editing) {
          this.Editor()
        } else {
          Column({ space: 16 }) {
            if (this.ready) {
              Text(this.scope.base).fontSize(13).fontColor($r('app.color.secondary'))
              this.Preferences()
              this.Library()
            } else if (!this.errorText) {
              Text('请先在「模型与连接」里设置服务地址。')
                .fontSize(16).fontColor($r('app.color.secondary'))
            }
          }.width('100%').padding({ left: 20, right: 20, top: 6, bottom: 28 }).alignItems(HorizontalAlign.Start)
        }
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').backgroundColor($r('app.color.launch_background'))
  }
}
