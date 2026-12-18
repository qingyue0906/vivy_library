part of 'translations.dart';

const Map<String, Map<AppLocale, String>> _dataStrings = {
  // ======== 快照 (Snapshot) ========
  'snapshot': {
    AppLocale.zhHans: '快照',
    AppLocale.zhHant: '快照',
    AppLocale.en: 'Snapshot',
    AppLocale.ja: 'スナップショット',
  },
  'snapshotManagement': {
    AppLocale.zhHans: '快照管理',
    AppLocale.zhHant: '快照管理',
    AppLocale.en: 'Snapshot Management',
    AppLocale.ja: 'スナップショット管理',
  },
  'createSnapshot': {
    AppLocale.zhHans: '创建快照',
    AppLocale.zhHant: '建立快照',
    AppLocale.en: 'Create Snapshot',
    AppLocale.ja: 'スナップショット作成',
  },
  'snapshotName': {
    AppLocale.zhHans: '快照名称',
    AppLocale.zhHant: '快照名稱',
    AppLocale.en: 'Snapshot Name',
    AppLocale.ja: 'スナップショット名',
  },
  'snapshotNote': {
    AppLocale.zhHans: '备注（可选）',
    AppLocale.zhHant: '備註（可選）',
    AppLocale.en: 'Note (optional)',
    AppLocale.ja: 'メモ（任意）',
  },
  'manageAllSnapshots': {
    AppLocale.zhHans: '管理所有快照',
    AppLocale.zhHant: '管理所有快照',
    AppLocale.en: 'Manage All Snapshots',
    AppLocale.ja: 'すべてのスナップショットを管理',
  },
  'openSnapshotDir': {
    AppLocale.zhHans: '打开快照文件夹',
    AppLocale.zhHant: '開啟快照資料夾',
    AppLocale.en: 'Open Snapshot Folder',
    AppLocale.ja: 'スナップショットフォルダを開く',
  },
  'back': {
    AppLocale.zhHans: '返回',
    AppLocale.zhHant: '返回',
    AppLocale.en: 'Back',
    AppLocale.ja: '戻る',
  },
  'noSnapshots': {
    AppLocale.zhHans: '该资源库暂无快照',
    AppLocale.zhHant: '該資源庫暫無快照',
    AppLocale.en: 'No snapshots for this library',
    AppLocale.ja: 'このライブラリにはスナップショットがありません',
  },
  'noSnapshotsAll': {
    AppLocale.zhHans: '暂无任何快照',
    AppLocale.zhHant: '暫無任何快照',
    AppLocale.en: 'No snapshots yet',
    AppLocale.ja: 'スナップショットはまだありません',
  },
  'snapshotCreating': {
    AppLocale.zhHans: '正在创建快照…',
    AppLocale.zhHant: '正在建立快照…',
    AppLocale.en: 'Creating snapshot…',
    AppLocale.ja: 'スナップショットを作成中…',
  },
  'snapshotCreated': {
    AppLocale.zhHans: '快照已创建',
    AppLocale.zhHant: '快照已建立',
    AppLocale.en: 'Snapshot created',
    AppLocale.ja: 'スナップショットを作成しました',
  },
  'snapshotCreateFailed': {
    AppLocale.zhHans: '创建快照失败',
    AppLocale.zhHant: '建立快照失敗',
    AppLocale.en: 'Failed to create snapshot',
    AppLocale.ja: 'スナップショットの作成に失敗しました',
  },
  'snapshotPreviewProgress': {
    AppLocale.zhHans: '处理预览图 {done}/{total} · {title}',
    AppLocale.zhHant: '處理預覽圖 {done}/{total} · {title}',
    AppLocale.en: 'Preview {done}/{total} · {title}',
    AppLocale.ja: 'プレビュー処理 {done}/{total} · {title}',
  },
  'snapshotEnumerating': {
    AppLocale.zhHans: '正在采集文件清单…（大库需要一会儿）',
    AppLocale.zhHant: '正在採集檔案清單…（大庫需要一會兒）',
    AppLocale.en:
        'Collecting file list… (may take a while for large libraries)',
    AppLocale.ja: 'ファイル一覧を収集中…（大きなライブラリでは時間がかかります）',
  },
  'snapshotNoNestedData': {
    AppLocale.zhHans: '此快照由旧版本创建，未记录子目录内容，请重新创建快照',
    AppLocale.zhHant: '此快照由舊版本建立，未記錄子目錄內容，請重新建立快照',
    AppLocale.en:
        'This snapshot was created by an older version and has no subfolder data. Recreate the snapshot to browse subfolders.',
    AppLocale.ja: 'このスナップショットは旧バージョンで作成されたため、サブフォルダの情報がありません。再作成してください。',
  },
  'snapshotNestedFiles': {
    AppLocale.zhHans: '快照记录子目录内容',
    AppLocale.zhHant: '快照記錄子目錄內容',
    AppLocale.en: 'Record subfolder contents in snapshots',
    AppLocale.ja: 'スナップショットにサブフォルダの内容を記録',
  },
  'snapshotNestedFilesDesc': {
    AppLocale.zhHans:
        '开启后创建快照时会递归记录项目内各子目录的文件清单（最多 8 层），\n快照模式下可逐层进入文件夹；快照体积与创建耗时随文件数增长。关闭则只记录项目顶层。',
    AppLocale.zhHant:
        '開啟後建立快照時會遞迴記錄專案內各子目錄的檔案清單（最多 8 層），\n快照模式下可逐層進入資料夾；快照體積與建立耗時隨檔案數增長。關閉則只記錄專案頂層。',
    AppLocale.en:
        'When enabled, snapshots recursively record the file listing of every subfolder (up to 8 levels), so folders can be browsed level by level in snapshot mode. Snapshot size and creation time grow with the file count. When disabled, only the item top level is recorded.',
    AppLocale.ja:
        '有効にすると、スナップショット作成時に各サブフォルダのファイル一覧を再帰的に記録します（最大 8 階層）。スナップショットモードでフォルダを階層的に閲覧できます。サイズと作成時間はファイル数に比例して増加します。無効の場合は最上位のみ記録します。',
  },
  'snapshotNotSupported': {
    AppLocale.zhHans: '快照模式不支持此操作',
    AppLocale.zhHant: '快照模式不支援此操作',
    AppLocale.en: 'Not supported in snapshot mode',
    AppLocale.ja: 'スナップショットモードではこの操作はできません',
  },
  'snapshotModeBanner': {
    AppLocale.zhHans: '正在查看快照：{name}（创建于 {time}）——快照仅供预览，不具备资源库功能',
    AppLocale.zhHant: '正在檢視快照：{name}（建立於 {time}）——快照僅供預覽，不具備資源庫功能',
    AppLocale.en:
        'Viewing snapshot: {name} (created {time}) — preview only, no library features',
    AppLocale.ja: 'スナップショットを表示中：{name}（作成 {time}）— プレビューのみ、ライブラリ機能はありません',
  },
  'backToLibrary': {
    AppLocale.zhHans: '返回资源库',
    AppLocale.zhHant: '返回資源庫',
    AppLocale.en: 'Back to Library',
    AppLocale.ja: 'ライブラリに戻る',
  },
  'snapshotBackSourceMissing': {
    AppLocale.zhHans: '原资源库路径不存在，已退出快照',
    AppLocale.zhHant: '原資源庫路徑不存在，已退出快照',
    AppLocale.en: 'Source library path no longer exists; exited snapshot',
    AppLocale.ja: '元のライブラリパスが存在しないため、スナップショットを終了しました',
  },
  'snapshotLoadFailed': {
    AppLocale.zhHans: '快照加载失败',
    AppLocale.zhHant: '快照載入失敗',
    AppLocale.en: 'Failed to load snapshot',
    AppLocale.ja: 'スナップショットの読み込みに失敗しました',
  },
  'deleteSnapshot': {
    AppLocale.zhHans: '删除快照',
    AppLocale.zhHant: '刪除快照',
    AppLocale.en: 'Delete Snapshot',
    AppLocale.ja: 'スナップショットを削除',
  },
  'deleteSnapshotConfirm': {
    AppLocale.zhHans: '确定删除快照"{name}"吗？此操作不可恢复。',
    AppLocale.zhHant: '確定刪除快照「{name}」嗎？此操作不可復原。',
    AppLocale.en: 'Delete snapshot "{name}"? This cannot be undone.',
    AppLocale.ja: 'スナップショット「{name}」を削除しますか？この操作は元に戻せません。',
  },
  'renameSnapshot': {
    AppLocale.zhHans: '重命名快照',
    AppLocale.zhHant: '重新命名快照',
    AppLocale.en: 'Rename Snapshot',
    AppLocale.ja: 'スナップショット名を変更',
  },
  'editLibraryPath': {
    AppLocale.zhHans: '编辑资源库路径',
    AppLocale.zhHant: '編輯資源庫路徑',
    AppLocale.en: 'Edit Library Path',
    AppLocale.ja: 'ライブラリパスを編集',
  },
  'libraryPath': {
    AppLocale.zhHans: '资源库路径',
    AppLocale.zhHant: '資源庫路徑',
    AppLocale.en: 'Library Path',
    AppLocale.ja: 'ライブラリパス',
  },
  'browseFolder': {
    AppLocale.zhHans: '浏览…',
    AppLocale.zhHant: '瀏覽…',
    AppLocale.en: 'Browse…',
    AppLocale.ja: '参照…',
  },
  'snapshotPathConflict': {
    AppLocale.zhHans: '该路径已被另一个快照组使用',
    AppLocale.zhHant: '該路徑已被另一個快照組使用',
    AppLocale.en: 'This path is already used by another snapshot group',
    AppLocale.ja: 'このパスは別のスナップショットグループで使用されています',
  },
  'snapshotPathUpdated': {
    AppLocale.zhHans: '资源库路径已更新',
    AppLocale.zhHant: '資源庫路徑已更新',
    AppLocale.en: 'Library path updated',
    AppLocale.ja: 'ライブラリパスを更新しました',
  },
  'snapshotPathUpdateFailed': {
    AppLocale.zhHans: '更新资源库路径失败',
    AppLocale.zhHant: '更新資源庫路徑失敗',
    AppLocale.en: 'Failed to update library path',
    AppLocale.ja: 'ライブラリパスの更新に失敗しました',
  },

  // ======== 来源信息（.source/） ========
  'delete': {
    AppLocale.zhHans: '删除',
    AppLocale.zhHant: '刪除',
    AppLocale.en: 'Delete',
    AppLocale.ja: '削除',
  },
  'sourceInfo': {
    AppLocale.zhHans: '来源信息',
    AppLocale.zhHant: '來源資訊',
    AppLocale.en: 'Source Info',
    AppLocale.ja: 'ソース情報',
  },
  'snapshotNoSourceData': {
    AppLocale.zhHans: '此快照未记录来源信息',
    AppLocale.zhHant: '此快照未記錄來源資訊',
    AppLocale.en: 'This snapshot has no source info recorded',
    AppLocale.ja: 'このスナップショットにはソース情報が記録されていません',
  },
  'srcManagerTitle': {
    AppLocale.zhHans: '来源信息',
    AppLocale.zhHant: '來源資訊',
    AppLocale.en: 'Source Info',
    AppLocale.ja: 'ソース情報',
  },
  'srcManagerReadOnly': {
    AppLocale.zhHans: '快照只读',
    AppLocale.zhHant: '快照唯讀',
    AppLocale.en: 'Snapshot (read-only)',
    AppLocale.ja: 'スナップショット（読み取り専用）',
  },
  // 来源管理页左栏标题行（与附件栏的 srcAttachmentsTitle 对应）
  'srcEntriesTitle': {
    AppLocale.zhHans: '来源',
    AppLocale.zhHant: '來源',
    AppLocale.en: 'Sources',
    AppLocale.ja: 'ソース',
  },
  'srcAdd': {
    AppLocale.zhHans: '添加来源',
    AppLocale.zhHant: '新增來源',
    AppLocale.en: 'Add Source',
    AppLocale.ja: 'ソースを追加',
  },
  'srcFilterOn': {
    AppLocale.zhHans: '已按 {n} 个文件过滤来源',
    AppLocale.zhHant: '已按 {n} 個檔案過濾來源',
    AppLocale.en: 'Filtered by {n} file(s)',
    AppLocale.ja: '{n} 件のファイルでフィルタ中',
  },
  'srcNoEntries': {
    AppLocale.zhHans: '暂无来源记录',
    AppLocale.zhHant: '暫無來源記錄',
    AppLocale.en: 'No source records yet',
    AppLocale.ja: 'ソース記録はまだありません',
  },
  'srcAttachmentsTitle': {
    AppLocale.zhHans: '附件',
    AppLocale.zhHant: '附件',
    AppLocale.en: 'Attachments',
    AppLocale.ja: '添付ファイル',
  },
  'srcNoAttachments': {
    AppLocale.zhHans: '暂无附件，可拖入文件或点击上方按钮添加',
    AppLocale.zhHant: '暫無附件，可拖入檔案或點擊上方按鈕新增',
    AppLocale.en: 'No attachments — drop files here or use the button above',
    AppLocale.ja: '添付ファイルはありません。ここにドロップするか上のボタンから追加',
  },
  'srcPlatform': {
    AppLocale.zhHans: '平台',
    AppLocale.zhHant: '平台',
    AppLocale.en: 'Platform',
    AppLocale.ja: 'プラットフォーム',
  },
  'srcDownload': {
    AppLocale.zhHans: '下载',
    AppLocale.zhHant: '下載',
    AppLocale.en: 'Download',
    AppLocale.ja: 'ダウンロード',
  },
  'srcProcessing': {
    AppLocale.zhHans: '处理',
    AppLocale.zhHant: '處理',
    AppLocale.en: 'Processing',
    AppLocale.ja: '処理',
  },
  'srcNote': {
    AppLocale.zhHans: '备注',
    AppLocale.zhHant: '備註',
    AppLocale.en: 'Note',
    AppLocale.ja: 'メモ',
  },
  'srcCopy': {
    AppLocale.zhHans: '复制',
    AppLocale.zhHant: '複製',
    AppLocale.en: 'Copy',
    AppLocale.ja: 'コピー',
  },
  'srcCopied': {
    AppLocale.zhHans: '已复制到剪贴板',
    AppLocale.zhHant: '已複製到剪貼簿',
    AppLocale.en: 'Copied to clipboard',
    AppLocale.ja: 'クリップボードにコピーしました',
  },
  'srcEmptySkipped': {
    AppLocale.zhHans: '来源内容为空，未保存',
    AppLocale.zhHant: '來源內容為空，未儲存',
    AppLocale.en: 'Empty source entry was not saved',
    AppLocale.ja: '空のソースは保存されませんでした',
  },
  'srcSaveFailed': {
    AppLocale.zhHans: '来源信息保存失败',
    AppLocale.zhHant: '來源資訊儲存失敗',
    AppLocale.en: 'Failed to save source info',
    AppLocale.ja: 'ソース情報の保存に失敗しました',
  },
  'srcOpenFailed': {
    AppLocale.zhHans: '打开失败',
    AppLocale.zhHant: '開啟失敗',
    AppLocale.en: 'Failed to open',
    AppLocale.ja: '開くのに失敗しました',
  },
  'srcAttachmentMissing': {
    AppLocale.zhHans: '附件不存在或已被删除',
    AppLocale.zhHant: '附件不存在或已被刪除',
    AppLocale.en: 'Attachment is missing or deleted',
    AppLocale.ja: '添付ファイルが存在しないか、削除されました',
  },
  'srcReadOnlyAttachment': {
    AppLocale.zhHans: '快照模式下附件不可打开',
    AppLocale.zhHant: '快照模式下附件不可開啟',
    AppLocale.en: 'Attachments cannot be opened in snapshot mode',
    AppLocale.ja: 'スナップショットモードでは添付ファイルを開けません',
  },
  'srcDeleteAttachment': {
    AppLocale.zhHans: '删除附件',
    AppLocale.zhHant: '刪除附件',
    AppLocale.en: 'Delete Attachment',
    AppLocale.ja: '添付ファイルを削除',
  },
  'srcDeleteConfirmTitle': {
    AppLocale.zhHans: '删除来源记录',
    AppLocale.zhHant: '刪除來源記錄',
    AppLocale.en: 'Delete Source Record',
    AppLocale.ja: 'ソース記録を削除',
  },
  'srcDeleteConfirm': {
    AppLocale.zhHans: '确定删除这条来源记录吗？不会删除项目文件本身。',
    AppLocale.zhHant: '確定刪除這條來源記錄嗎？不會刪除專案檔案本身。',
    AppLocale.en:
        'Delete this source record? Project files themselves are not affected.',
    AppLocale.ja: 'このソース記録を削除しますか？プロジェクトファイルには影響しません。',
  },
  'srcDeleteAttachmentConfirmTitle': {
    AppLocale.zhHans: '删除附件',
    AppLocale.zhHant: '刪除附件',
    AppLocale.en: 'Delete Attachment',
    AppLocale.ja: '添付ファイルを削除',
  },
  'srcDeleteAttachmentConfirm': {
    AppLocale.zhHans: '确定删除附件文件“{name}”吗？引用它的来源条目会同步移除引用。',
    AppLocale.zhHant: '確定刪除附件檔案「{name}」嗎？引用它的來源條目會同步移除引用。',
    AppLocale.en:
        'Delete attachment file "{name}"? References in source entries will be removed as well.',
    AppLocale.ja: '添付ファイル「{name}」を削除しますか？参照するソース項目からも参照が削除されます。',
  },
  'srcDeleteAttachmentFailed': {
    AppLocale.zhHans: '附件删除失败',
    AppLocale.zhHant: '附件刪除失敗',
    AppLocale.en: 'Failed to delete attachment',
    AppLocale.ja: '添付ファイルの削除に失敗しました',
  },
  'srcEditTitle': {
    AppLocale.zhHans: '编辑来源',
    AppLocale.zhHant: '編輯來源',
    AppLocale.en: 'Edit Source',
    AppLocale.ja: 'ソースを編集',
  },
  'srcAddTitle': {
    AppLocale.zhHans: '添加来源',
    AppLocale.zhHant: '新增來源',
    AppLocale.en: 'Add Source',
    AppLocale.ja: 'ソースを追加',
  },
  'srcFiles': {
    AppLocale.zhHans: '关联文件',
    AppLocale.zhHant: '關聯檔案',
    AppLocale.en: 'Linked Files',
    AppLocale.ja: '関連ファイル',
  },
  'srcNoFileChip': {
    AppLocale.zhHans: '未关联文件',
    AppLocale.zhHant: '未關聯檔案',
    AppLocale.en: 'No linked files',
    AppLocale.ja: '関連ファイルなし',
  },
  'srcAddBinding': {
    AppLocale.zhHans: '添加关联',
    AppLocale.zhHant: '新增關聯',
    AppLocale.en: 'Add Link',
    AppLocale.ja: '関連を追加',
  },
  'srcPickBindingTitle': {
    AppLocale.zhHans: '选择关联的文件或文件夹',
    AppLocale.zhHant: '選擇關聯的檔案或資料夾',
    AppLocale.en: 'Select files or folders to link',
    AppLocale.ja: '関連付けるファイル/フォルダを選択',
  },
  'srcPickBindingHint': {
    AppLocale.zhHans: '勾选项目内的文件或文件夹。选中文件夹即代表包含其全部子文件。',
    AppLocale.zhHant: '勾選專案內的檔案或資料夾。選中資料夾即代表包含其全部子檔案。',
    AppLocale.en:
        'Check files or folders in this item. Selecting a folder covers all files inside it.',
    AppLocale.ja: '項目内のファイル/フォルダにチェック。フォルダを選ぶと配下の全ファイルを含みます。',
  },
  'srcPickBindingEmpty': {
    AppLocale.zhHans: '项目内没有可选的文件',
    AppLocale.zhHant: '專案內沒有可選的檔案',
    AppLocale.en: 'No selectable files in this item',
    AppLocale.ja: '選択できるファイルがありません',
  },
  'srcPicked': {
    AppLocale.zhHans: '已选',
    AppLocale.zhHant: '已選',
    AppLocale.en: 'Selected',
    AppLocale.ja: '選択済み',
  },
  'srcEmptyFolder': {
    AppLocale.zhHans: '（空文件夹）',
    AppLocale.zhHant: '（空資料夾）',
    AppLocale.en: '(empty folder)',
    AppLocale.ja: '（空のフォルダ）',
  },
  'srcIncludedByParent': {
    AppLocale.zhHans: '已被上级包含',
    AppLocale.zhHant: '已被上級包含',
    AppLocale.en: 'included above',
    AppLocale.ja: '上位に含まれる',
  },
  'srcPlatformUrl': {
    AppLocale.zhHans: '平台网址',
    AppLocale.zhHant: '平台網址',
    AppLocale.en: 'Platform URL',
    AppLocale.ja: 'プラットフォーム URL',
  },
  'srcDownloadUrl': {
    AppLocale.zhHans: '下载链接',
    AppLocale.zhHant: '下載連結',
    AppLocale.en: 'Download Link',
    AppLocale.ja: 'ダウンロードリンク',
  },
  'srcDownloadUrlHint': {
    AppLocale.zhHans: '直链、网盘分享链接与提取码等，可多行',
    AppLocale.zhHant: '直鏈、網盤分享連結與提取碼等，可多行',
    AppLocale.en:
        'Direct link, cloud share link & extraction code, etc. (multi-line)',
    AppLocale.ja: '直リンク、クラウド共有リンクとパスコードなど（複数行可）',
  },
  'srcProcessingHint': {
    AppLocale.zhHans: '压缩包密码、二次压制说明等',
    AppLocale.zhHant: '壓縮包密碼、二次壓制說明等',
    AppLocale.en: 'Archive password, re-encode notes, etc.',
    AppLocale.ja: '圧縮パスワード、再エンコードの説明など',
  },
  'srcAttachments': {
    AppLocale.zhHans: '附件',
    AppLocale.zhHant: '附件',
    AppLocale.en: 'Attachments',
    AppLocale.ja: '添付ファイル',
  },
  'srcNoAttachment': {
    AppLocale.zhHans: '无附件',
    AppLocale.zhHant: '無附件',
    AppLocale.en: 'No attachments',
    AppLocale.ja: '添付ファイルなし',
  },
  'srcAddAttachment': {
    AppLocale.zhHans: '添加附件',
    AppLocale.zhHant: '新增附件',
    AppLocale.en: 'Add Attachment',
    AppLocale.ja: '添付ファイルを追加',
  },
  // 编辑来源里的「已有附件」：引用 .source/files/ 里已存在的附件（不复制）
  'srcAddExistingAttachment': {
    AppLocale.zhHans: '已有附件',
    AppLocale.zhHant: '已有附件',
    AppLocale.en: 'Existing',
    AppLocale.ja: '既存',
  },
  'srcPickAttachmentTitle': {
    AppLocale.zhHans: '选择已有附件',
    AppLocale.zhHant: '選擇已有附件',
    AppLocale.en: 'Pick Existing Attachments',
    AppLocale.ja: '既存の添付を選択',
  },
  'srcPickAttachmentHint': {
    AppLocale.zhHans: '勾选已存放在 .source/files/ 中的附件；引用已有附件不会再复制一份。',
    AppLocale.zhHant: '勾選已存放在 .source/files/ 中的附件；引用已有附件不會再複製一份。',
    AppLocale.en:
        'Check attachments already stored in .source/files/. '
        'Picking an existing one does not copy it again.',
    AppLocale.ja:
        'すでに .source/files/ にある添付を選択します。'
        '既存を選んでも再コピーされません。',
  },
  'srcPickAttachmentEmpty': {
    AppLocale.zhHans: '没有其他可用附件',
    AppLocale.zhHant: '沒有其他可用附件',
    AppLocale.en: 'No other attachments available',
    AppLocale.ja: '他に選べる添付はありません',
  },
  'srcDropAttachHint': {
    AppLocale.zhHans: '也可拖入文件；新增的附件在保存时才会复制进来',
    AppLocale.zhHant: '也可拖入檔案；新增的附件在儲存時才會複製進來',
    AppLocale.en:
        'Or drag files here — new attachments are copied in when you save',
    AppLocale.ja: 'ファイルをここにドロップ（追加分は保存時に取り込みます）',
  },
  'srcImportFailed': {
    AppLocale.zhHans: '部分附件导入失败，请重试',
    AppLocale.zhHant: '部分附件匯入失敗，請重試',
    AppLocale.en: 'Some attachments failed to import — please retry',
    AppLocale.ja: '一部の添付ファイルを取り込めませんでした。再試行してください',
  },
};
