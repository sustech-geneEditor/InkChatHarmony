import { Topic, topicLabel, KINDS } from '../core/MemoryBook';
import { memoryDay } from '../core/MemoryDatabase';
import { MemoryScope, Note, matchesNote, characterCount } from '../core/MemoryPolicy';

@Component
export struct MemoryPanel {
  @Prop scope: MemoryScope;
  @Prop ready: boolean;
  @Prop paused: boolean;
  @Prop errorText: string;
  @Prop initialQuery: string;
  onExplore: (view: string, id: string) => void = () => {};
  @Prop topics: Topic[] = [];
  onTopic: (action: string, d: Topic, text: string) => Promise<string> = () => Promise.resolve('');
  versions: (id: string) => Topic[] = () => [];
  @State private detail: Topic = new Topic();
  @State private older: Topic[] = [];
  @State private filter: string = '';
  @State private editingTopic: string = '';
  @State private content: string = '';
  onHistory: (value: boolean) => void = () => {};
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

  private visibleTopics(): Topic[] {
    const q = this.query.trim().toLowerCase();
    const rows = this.topics.filter((d: Topic): boolean => (!this.filter || this.filter === 'recent' ||
      d.type === this.filter) && (!q || [d.title, d.description, d.content].concat(d.aliases).join(' ').toLowerCase().includes(q) ||
      this.scope.notes.some((n: Note): boolean => n.id === d.id && matchesNote(n, q))));
    return this.filter === 'recent' ? rows.sort((a: Topic, b: Topic): number => b.updated - a.updated) : rows;
  }

  private showTopic(d: Topic): void {
    this.detail = d;
    this.content = d.content;
    this.older = this.versions(d.id);
    this.feedback = '';
  }

  private async act(action: string): Promise<void> {
    const error = await this.onTopic(action, this.detail, this.content.trim());
    if (error) {
      this.issue = error;
      return;
    }
    this.issue = '';
    this.editingTopic = '';
    this.detail = new Topic();
    this.older = [];
    this.feedback = action === 'delete' ? '已删除记忆' : '已更新记忆';
  }

  private confirmTopic(action: string): void {
    const remove = action === 'delete';
    this.getUIContext().showAlertDialog({
      title: remove ? '删除这条记忆？' : '恢复上一版本？',
      message: remove ? '同时清除旧版本和关联的检索记录。原聊天仍保留。' :
        '当前　' + this.detail.content + '\n恢复　' + this.older[0].content,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: remove ? '删除' : '恢复', action: () => { this.act(action); } }
    });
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
      message: '选中的目录和内容会发给当前模型。允许回看历史时还会发送相关问答短片段。调用工具后模型会继续回答，可能产生额外费用。' +
        (this.scope.automatic ? '只从新对话学习，可随时编辑或删除。' : ''),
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
      this.Option('使用长期记忆', this.scope.enabled && !this.paused, this.ready, () => this.toggle())
      Divider().color($r('app.color.launch_background'))
      this.Option('自动更新记忆', this.scope.enabled && this.scope.automatic && !this.paused,
        this.ready && this.scope.enabled && !this.paused, () => this.onToggle(true, !this.scope.automatic))
      Text('从新的成功问答中学习。关闭后停止自动写入和新增历史索引，仍可手动保存。')
        .fontSize(13).lineHeight(20).fontColor($r('app.color.secondary'))
      Divider().color($r('app.color.launch_background'))
      this.Option('允许回看历史', this.scope.history && this.scope.enabled && !this.paused,
        this.ready && this.scope.enabled && !this.paused, () => this.onHistory(!this.scope.history))
      Text('允许将其他对话中相关的问答短片段发送给当前模型。可从历史对话手动加入旧聊天。')
        .fontSize(13).lineHeight(20).fontColor($r('app.color.secondary'))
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
    Text('记忆在本机加密保存。选中的内容会发给当前模型。联网只提取公开检索词，临时聊天不读写记忆。')
      .fontSize(14).lineHeight(21).fontColor($r('app.color.secondary'))
  }

  @Builder
  Link(label: string, view: string) {
    Button(label).fontSize(14).layoutWeight(1).height(42).fontColor($r('app.color.ink'))
      .backgroundColor($r('app.color.surface')).onClick(() => this.onExplore(view, ''))
  }

  @Builder
  TopicAction(label: string, action: string) {
    Button(label).fontSize(13).height(36).layoutWeight(1).fontColor($r('app.color.ink'))
      .backgroundColor($r('app.color.surface')).enabled(!this.paused)
      .onClick(() => {
        if (action === 'edit') {
          this.editingTopic = action;
        } else if (action === 'undo' || action === 'delete') {
          this.confirmTopic(action);
        } else {
          this.act(action);
        }
      })
  }

  @Builder
  TopicDetail() {
    Column({ space: 14 }) {
      Text(this.detail.title).fontSize(21).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      Text(topicLabel(this.detail.type) + '  ·  v' + this.detail.version + '  ·  ' + memoryDay(this.detail.updated) +
        (this.detail.source === 'auto' ? '  ·  自动' : (this.detail.source === 'manual' ? '  ·  手动' : '  ·  你要求记住')))
        .fontSize(13).fontColor($r('app.color.secondary'))
      Text(this.detail.content).fontSize(17).lineHeight(26).fontColor($r('app.color.ink')).copyOption(CopyOptions.LocalDevice)
      if (this.detail.aliases.length) {
        Text(this.detail.aliases.join('  ·  ')).fontSize(13).fontColor($r('app.color.secondary'))
      }
      if (this.detail.mid) {
        Text('依据  ·  ' + this.detail.evidence).fontSize(14).lineHeight(22).fontColor($r('app.color.secondary'))
        Button('查看原对话  ›').backgroundColor(Color.Transparent).fontColor($r('app.color.source'))
          .onClick(() => this.act('source'))
      } else if (this.detail.profile && this.scope.notes.some((n: Note): boolean => n.id === this.detail.id && !!n.linked)) {
        Button('查看依据  ›').backgroundColor(Color.Transparent).fontColor($r('app.color.source'))
          .onClick(() => this.onExplore('evidence', this.detail.id))
      }
      Button('围绕此主题新建对话').width('100%').height(44).backgroundColor($r('app.color.ink'))
        .fontColor($r('app.color.launch_background')).onClick(() => this.act('chat'))
      Row({ space: 6 }) {
        this.TopicAction(this.detail.pinned ? '取消置顶' : '置顶', 'pin')
        this.TopicAction(this.detail.locked ? '解锁' : '锁定', 'lock')
        this.TopicAction('编辑', 'edit')
        this.TopicAction('删除', 'delete')
      }.width('100%')
      if (this.older.length) {
        Row() {
          Text('版本记录').fontSize(17).fontColor($r('app.color.ink')).layoutWeight(1)
          this.TopicAction('撤销最近更新', 'undo')
        }.width('100%')
        ForEach(this.older, (d: Topic) => {
          Text('v' + d.version + '  ·  ' + memoryDay(d.updated) + '  ' + d.content)
            .fontSize(14).lineHeight(22).fontColor($r('app.color.secondary'))
        }, (d: Topic): string => d.id + '-' + d.version)
      }
    }.padding(20).width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  TopicEditor() {
    Column({ space: 14 }) {
      Text(this.editingTopic === 'instructions' ? '长期指令只能由你修改，会随记忆目录发给模型。' : '编辑后将作为手动记忆保留。')
        .fontSize(14).lineHeight(22).fontColor($r('app.color.secondary'))
      TextArea({ text: this.content, placeholder: '写下希望长期保留的内容' })
        .height(200).fontSize(16).fontColor($r('app.color.ink')).backgroundColor($r('app.color.surface'))
        .maxLength(this.editingTopic === 'instructions' ? 360 : (this.detail.profile ? 120 : 320))
        .onChange((s: string) => { this.content = s; this.issue = ''; })
      Button('保存').width('100%').height(46).backgroundColor($r('app.color.ink'))
        .fontColor($r('app.color.launch_background')).onClick(() => this.act(this.editingTopic))
    }.width('100%').padding(20)
  }

  @Builder
  Library() {
    Column({ space: 8 }) {
      Row() {
        Text('长期指令').fontSize(17).fontWeight(FontWeight.Medium).layoutWeight(1).fontColor($r('app.color.ink'))
        Button('编辑  ›').fontSize(14).fontColor($r('app.color.source')).backgroundColor(Color.Transparent)
          .enabled(!this.paused).onClick(() => { this.editingTopic = 'instructions'; this.content = this.scope.instructions; })
      }.width('100%')
      Text(this.scope.instructions || '写下希望墨聊始终遵循的偏好。').fontSize(14).lineHeight(21)
        .fontColor($r('app.color.secondary')).maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.padding(14).width('100%').alignItems(HorizontalAlign.Start).backgroundColor($r('app.color.surface')).borderRadius(16)
    Row() {
      Text('记忆目录  ' + this.topics.length).fontSize(18).fontWeight(FontWeight.Medium)
        .layoutWeight(1).fontColor($r('app.color.ink'))
      Button('＋ 添加').height(36).fontSize(14).enabled(this.ready && !this.paused)
        .backgroundColor($r('app.color.ink')).fontColor($r('app.color.launch_background'))
        .onClick(() => this.edit('', ''))
    }.width('100%')
    if (this.feedback) {
      Text(this.feedback).fontSize(14).fontColor($r('app.color.secondary'))
    }
    TextInput({ text: this.query, placeholder: '搜索主题、别名或内容' }).height(44)
      .backgroundColor($r('app.color.surface')).fontColor($r('app.color.ink')).fontSize(15)
      .onChange((v: string) => { this.query = v; this.shown = 20; })
    Scroll() {
      Row({ space: 6 }) {
        ForEach(['', 'recent'].concat(KINDS), (type: string) => {
          Button(!type ? '全部' : type === 'recent' ? '最近更新' : topicLabel(type)).height(34).fontSize(13)
            .backgroundColor(this.filter === type ? $r('app.color.ink') : $r('app.color.surface'))
            .fontColor(this.filter === type ? $r('app.color.launch_background') : $r('app.color.ink'))
            .onClick(() => { this.filter = type; this.shown = 20; })
        }, (type: string): string => 'tab-' + type + this.filter)
      }
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
    if (!this.visibleTopics().length) {
      Text(this.topics.length ? '没有匹配的记忆。' : '还没有主题。你可以手动添加，也可以在聊天时让墨聊记住。')
        .fontSize(14).lineHeight(22).fontColor($r('app.color.secondary'))
    }
    ForEach(this.visibleTopics().slice(0, this.shown), (d: Topic) => {
      Column({ space: 6 }) {
        Text((d.pinned ? '置顶  ·  ' : '') + topicLabel(d.type) + (d.locked ? '  ·  已锁定' : '') + '  ·  ' + memoryDay(d.updated))
          .fontSize(12).fontColor($r('app.color.secondary'))
        Text(d.title + '  ›').fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        if (d.title !== d.description) {
          Text(d.description).maxLines(2).fontSize(14).lineHeight(21).fontColor($r('app.color.secondary'))
        }
        Divider().color($r('app.color.surface')).margin({ top: 6 })
      }.width('100%').alignItems(HorizontalAlign.Start).onClick(() => this.showTopic(d))
    }, (d: Topic): string => d.id + '-' + d.version)
    if (this.visibleTopics().length > this.shown) {
      Button('显示更多记忆').width('100%').height(42).backgroundColor($r('app.color.surface'))
        .fontColor($r('app.color.ink')).onClick(() => { this.shown += 20; })
    }
    if (this.ready && !this.query.trim()) {
      Row() {
        Text('清空后新建对话').fontSize(14).fontColor($r('app.color.secondary')).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.fresh }).selectedColor($r('app.color.ink'))
          .onChange((value: boolean) => { this.fresh = value; })
      }.width('100%')
      Button('清空当前账号的全部记忆').width('100%').height(44).backgroundColor($r('app.color.surface'))
        .fontColor($r('app.color.warning')).onClick(() => this.remove(''))
    }
  }

  build() {
    Column() {
      Row() {
        Text(this.editingTopic === 'instructions' ? '长期指令' : this.editingTopic ? '编辑记忆' :
          this.detail.id ? '主题详情' : this.editing ? '添加记忆' : '记忆中心')
          .fontSize(22).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink')).layoutWeight(1)
        Button(this.editing || this.editingTopic || this.detail.id ? '返回' : '完成').height(40).backgroundColor($r('app.color.surface'))
          .fontColor($r('app.color.ink')).onClick(() => {
            this.issue = '';
            if (this.editingTopic) {
              this.editingTopic = '';
              this.content = this.detail.content;
            } else if (this.detail.id) {
              this.detail = new Topic();
            } else if (this.editing) {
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
      if (this.issue && !this.editing) {
        Text(this.issue).fontSize(14).fontColor($r('app.color.warning')).padding(12)
      }
      Scroll() {
        if (this.editingTopic) {
          this.TopicEditor()
        } else if (this.detail.id) {
          this.TopicDetail()
        } else if (this.editing) {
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
