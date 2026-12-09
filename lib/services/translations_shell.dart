part of 'translations.dart';

const Map<String, Map<AppLocale, String>> _shellStrings = {
  // ======== top_bar ========
  'settingsTooltip': {
    AppLocale.zhHans: '设置',
    AppLocale.zhHant: '設定',
    AppLocale.en: 'Settings',
    AppLocale.ja: '設定',
  },
  'searchHint': {
    AppLocale.zhHans: '搜索...',
    AppLocale.zhHant: '搜尋...',
    AppLocale.en: 'Search...',
    AppLocale.ja: '検索...',
  },
  'sortName': {
    AppLocale.zhHans: '名称',
    AppLocale.zhHant: '名稱',
    AppLocale.en: 'Name',
    AppLocale.ja: '名前',
  },
  'collapseSingleFileFolders': {
    AppLocale.zhHans: '折叠单文件文件夹',
    AppLocale.zhHant: '摺疊單檔案資料夾',
    AppLocale.en: 'Collapse single-file folders',
    AppLocale.ja: '単一ファイルのフォルダーを折りたたむ',
  },
  'collapseSingleFileFoldersHint': {
    AppLocale.zhHans: '播放列表中仅含一个文件的文件夹折叠为「文件夹/文件」条目，支持多层嵌套（如 文件夹1/文件夹2/文件）',
    AppLocale.zhHant: '播放清單中僅含一個檔案的資料夾摺疊為「資料夾/檔案」條目，支援多層巢狀（如 資料夾1/資料夾2/檔案）',
    AppLocale.en:
        'Folders containing a single file are collapsed into one "folder/file" entry in playlists, supporting multi-level nesting (e.g. folder1/folder2/file)',
    AppLocale.ja:
        'プレイリスト内でファイルが1つだけのフォルダーを「フォルダー/ファイル」の1エントリに折りたたみます（例：フォルダー1/フォルダー2/ファイル）',
  },
  'playlistSection': {
    AppLocale.zhHans: '播放列表',
    AppLocale.zhHant: '播放清單',
    AppLocale.en: 'Playlist',
    AppLocale.ja: 'プレイリスト',
  },
  'sortSize': {
    AppLocale.zhHans: '大小',
    AppLocale.zhHant: '大小',
    AppLocale.en: 'Size',
    AppLocale.ja: 'サイズ',
  },
  'sortDate': {
    AppLocale.zhHans: '日期',
    AppLocale.zhHant: '日期',
    AppLocale.en: 'Date',
    AppLocale.ja: '日付',
  },
  'sortMethod': {
    AppLocale.zhHans: '排序方式',
    AppLocale.zhHant: '排序方式',
    AppLocale.en: 'Sort Method',
    AppLocale.ja: 'ソート方法',
  },
  'sortAsc': {
    AppLocale.zhHans: '当前:升序',
    AppLocale.zhHant: '目前:升序',
    AppLocale.en: 'Ascending',
    AppLocale.ja: '昇順',
  },
  'sortDesc': {
    AppLocale.zhHans: '当前:降序',
    AppLocale.zhHant: '目前:降序',
    AppLocale.en: 'Descending',
    AppLocale.ja: '降順',
  },
  'refreshTooltip': {
    AppLocale.zhHans: '刷新',
    AppLocale.zhHant: '重新整理',
    AppLocale.en: 'Refresh',
    AppLocale.ja: '更新',
  },
  'contentFilter': {
    AppLocale.zhHans: '内容筛选',
    AppLocale.zhHant: '內容篩選',
    AppLocale.en: 'Content Filter',
    AppLocale.ja: 'コンテンツフィルター',
  },
  'ratingSection': {
    AppLocale.zhHans: '分级',
    AppLocale.zhHant: '評級',
    AppLocale.en: 'Rating',
    AppLocale.ja: 'レーティング',
  },
  'typeSection': {
    AppLocale.zhHans: '类型',
    AppLocale.zhHant: '類型',
    AppLocale.en: 'Type',
    AppLocale.ja: 'タイプ',
  },
  // 内容筛选：来源维度 + 标星维度的「未标星」（「标星」复用已有的 star 键）
  'sourceSection': {
    AppLocale.zhHans: '来源',
    AppLocale.zhHant: '來源',
    AppLocale.en: 'Source',
    AppLocale.ja: 'ソース',
  },
  'filterHasSource': {
    AppLocale.zhHans: '有来源',
    AppLocale.zhHant: '有來源',
    AppLocale.en: 'Has Source',
    AppLocale.ja: 'ソースあり',
  },
  'filterNoSource': {
    AppLocale.zhHans: '无来源',
    AppLocale.zhHant: '無來源',
    AppLocale.en: 'No Source',
    AppLocale.ja: 'ソースなし',
  },
  'filterUnstarred': {
    AppLocale.zhHans: '未标星',
    AppLocale.zhHant: '未標星',
    AppLocale.en: 'Not Starred',
    AppLocale.ja: 'スターなし',
  },
  'otherOption': {
    AppLocale.zhHans: '其他',
    AppLocale.zhHant: '其他',
    AppLocale.en: 'Other',
    AppLocale.ja: 'その他',
  },
  'clearAll': {
    AppLocale.zhHans: '清除',
    AppLocale.zhHant: '清除',
    AppLocale.en: 'Clear',
    AppLocale.ja: 'クリア',
  },
  'filterActive': {
    AppLocale.zhHans: '已筛选',
    AppLocale.zhHant: '已篩選',
    AppLocale.en: 'Filtered',
    AppLocale.ja: '絞り込み中',
  },

  // ======== library_root_selector ========
  'selectLibrary': {
    AppLocale.zhHans: '选择资源库',
    AppLocale.zhHant: '選擇資源庫',
    AppLocale.en: 'Select Library',
    AppLocale.ja: 'ライブラリを選択',
  },
  'librarySelector': {
    AppLocale.zhHans: '资源库选择器',
    AppLocale.zhHant: '資源庫選擇器',
    AppLocale.en: 'Library Selector',
    AppLocale.ja: 'ライブラリセレクタ',
  },
  'searchLibrary': {
    AppLocale.zhHans: '搜索资源库名称或路径...',
    AppLocale.zhHant: '搜尋資源庫名稱或路徑...',
    AppLocale.en: 'Search library name or path...',
    AppLocale.ja: 'ライブラリ名またはパスを検索...',
  },
  'noLibraries': {
    AppLocale.zhHans: '还没有添加任何资源库',
    AppLocale.zhHant: '還沒有新增任何資源庫',
    AppLocale.en: 'No libraries added yet',
    AppLocale.ja: 'ライブラリが追加されていません',
  },
  'noMatch': {
    AppLocale.zhHans: '没有匹配的资源库',
    AppLocale.zhHant: '沒有匹配的資源庫',
    AppLocale.en: 'No matching libraries',
    AppLocale.ja: '一致するライブラリがありません',
  },
  'openOtherLibrary': {
    AppLocale.zhHans: '打开其他资源库...',
    AppLocale.zhHant: '開啟其他資源庫...',
    AppLocale.en: 'Open Other Library...',
    AppLocale.ja: '他のライブラリを開く...',
  },
  'libraryDisplayName': {
    AppLocale.zhHans: '资源库显示名称',
    AppLocale.zhHant: '資源庫顯示名稱',
    AppLocale.en: 'Library display name',
    AppLocale.ja: 'ライブラリ表示名',
  },
  'saveTooltip': {
    AppLocale.zhHans: '保存',
    AppLocale.zhHant: '儲存',
    AppLocale.en: 'Save',
    AppLocale.ja: '保存',
  },
  'cancelTooltip': {
    AppLocale.zhHans: '取消',
    AppLocale.zhHant: '取消',
    AppLocale.en: 'Cancel',
    AppLocale.ja: 'キャンセル',
  },
  'renameLibrary': {
    AppLocale.zhHans: '命名资源库',
    AppLocale.zhHant: '命名資源庫',
    AppLocale.en: 'Rename Library',
    AppLocale.ja: 'ライブラリ名を変更',
  },
  'openExplorer': {
    AppLocale.zhHans: '在资源管理器中打开',
    AppLocale.zhHant: '在檔案總管中開啟',
    AppLocale.en: 'Open in Explorer',
    AppLocale.ja: 'エクスプローラで開く',
  },
  'removeFromList': {
    AppLocale.zhHans: '从列表中删除',
    AppLocale.zhHant: '從列表中刪除',
    AppLocale.en: 'Remove from list',
    AppLocale.ja: 'リストから削除',
  },
  'selectLibraryDir': {
    AppLocale.zhHans: '选择资源库根目录',
    AppLocale.zhHant: '選擇資源庫根目錄',
    AppLocale.en: 'Select library root directory',
    AppLocale.ja: 'ライブラリのルートディレクトリを選択',
  },

  // ======== reference_editor ========
  'addReference': {
    AppLocale.zhHans: '添加引用',
    AppLocale.zhHant: '新增引用',
    AppLocale.en: 'Add Reference',
    AppLocale.ja: '参照を追加',
  },
  'manualUuidHint': {
    AppLocale.zhHans: '手动输入 UUID',
    AppLocale.zhHant: '手動輸入 UUID',
    AppLocale.en: 'Enter UUID manually',
    AppLocale.ja: 'UUID を手動入力',
  },
  'referenceUuidInvalid': {
    AppLocale.zhHans: 'UUID 格式不正确',
    AppLocale.zhHant: 'UUID 格式不正確',
    AppLocale.en: 'Invalid UUID',
    AppLocale.ja: 'UUID の形式が正しくありません',
  },
  'referenceBroken': {
    AppLocale.zhHans: '引用目标不存在',
    AppLocale.zhHant: '引用目標不存在',
    AppLocale.en: 'Missing reference target',
    AppLocale.ja: '参照先が存在しません',
  },
  'referencePickerTitle': {
    AppLocale.zhHans: '选择引用项目',
    AppLocale.zhHant: '選擇引用項目',
    AppLocale.en: 'Select References',
    AppLocale.ja: '参照項目を選択',
  },
  'referenceSearchHint': {
    AppLocale.zhHans: '搜索标题、路径、类型、标签...',
    AppLocale.zhHant: '搜尋標題、路徑、類型、標籤...',
    AppLocale.en: 'Search title, path, type, tags...',
    AppLocale.ja: 'タイトル、パス、種類、タグを検索...',
  },
  'referenceNoCandidates': {
    AppLocale.zhHans: '没有可引用的项目',
    AppLocale.zhHant: '沒有可引用的項目',
    AppLocale.en: 'No projects available',
    AppLocale.ja: '参照できる項目がありません',
  },
  'referenceWillGenUuid': {
    AppLocale.zhHans: '选择后将自动生成 UUID',
    AppLocale.zhHant: '選擇後將自動產生 UUID',
    AppLocale.en: 'A UUID will be generated on selection',
    AppLocale.ja: '選択時に UUID を自動生成します',
  },
  'referenceAddCount': {
    AppLocale.zhHans: '添加 ({n})',
    AppLocale.zhHant: '新增 ({n})',
    AppLocale.en: 'Add ({n})',
    AppLocale.ja: '追加 ({n})',
  },
  // ======== category_panel ========
  'allItems': {
    AppLocale.zhHans: '全部项目',
    AppLocale.zhHant: '全部專案',
    AppLocale.en: 'All Items',
    AppLocale.ja: 'すべての項目',
  },
  'rootDir': {
    AppLocale.zhHans: '根目录',
    AppLocale.zhHant: '根目錄',
    AppLocale.en: 'Root',
    AppLocale.ja: 'ルート',
  },

  // ======== library_state ========
  'allClass': {
    AppLocale.zhHans: '全部',
    AppLocale.zhHant: '全部',
    AppLocale.en: 'All',
    AppLocale.ja: 'すべて',
  },
  'unclassified': {
    AppLocale.zhHans: '未分类',
    AppLocale.zhHant: '未分類',
    AppLocale.en: 'Unclassified',
    AppLocale.ja: '未分類',
  },

  // ======== shell_page ========
  'scanFailed': {
    AppLocale.zhHans: '扫描失败: {error}',
    AppLocale.zhHant: '掃描失敗: {error}',
    AppLocale.en: 'Scan failed: {error}',
    AppLocale.ja: 'スキャン失敗: {error}',
  },
  'selectLibraryFirst': {
    AppLocale.zhHans: '请先选择一个资源库目录',
    AppLocale.zhHant: '請先選擇一個資源庫目錄',
    AppLocale.en: 'Please select a library directory first',
    AppLocale.ja: '最初にライブラリディレクトリを選択してください',
  },
  'targetNotFound': {
    AppLocale.zhHans: '找不到目标项目',
    AppLocale.zhHant: '找不到目標專案',
    AppLocale.en: 'Target item not found',
    AppLocale.ja: '対象の項目が見つかりません',
  },

  // ======== item_info ========
  'noDescription': {
    AppLocale.zhHans: '无描述',
    AppLocale.zhHant: '無描述',
    AppLocale.en: 'No description',
    AppLocale.ja: '説明なし',
  },

  // ======== create_item_dialog / image_cropper ========
  'create': {
    AppLocale.zhHans: '创建',
    AppLocale.zhHant: '創建',
    AppLocale.en: 'Create',
    AppLocale.ja: '作成',
  },
  'createItem': {
    AppLocale.zhHans: '创建项目',
    AppLocale.zhHant: '創建項目',
    AppLocale.en: 'Create Item',
    AppLocale.ja: '項目を作成',
  },
  'createFailed': {
    AppLocale.zhHans: '创建失败',
    AppLocale.zhHant: '創建失敗',
    AppLocale.en: 'Create failed',
    AppLocale.ja: '作成失敗',
  },
  'parentFolder': {
    AppLocale.zhHans: '父文件夹',
    AppLocale.zhHant: '父文件夾',
    AppLocale.en: 'Parent Folder',
    AppLocale.ja: '親フォルダ',
  },
  'tapToSelectFolder': {
    AppLocale.zhHans: '点击选择文件夹',
    AppLocale.zhHant: '點擊選擇文件夾',
    AppLocale.en: 'Tap to select folder',
    AppLocale.ja: 'タップしてフォルダを選択',
  },
  'selectParentFolder': {
    AppLocale.zhHans: '请选择父文件夹',
    AppLocale.zhHant: '請選擇父文件夾',
    AppLocale.en: 'Please select a parent folder',
    AppLocale.ja: '親フォルダを選択してください',
  },
  'titleRequired': {
    AppLocale.zhHans: '请输入项目名称',
    AppLocale.zhHant: '請輸入項目名稱',
    AppLocale.en: 'Please enter item name',
    AppLocale.ja: '項目名を入力してください',
  },
  'previewImage': {
    AppLocale.zhHans: '预览图',
    AppLocale.zhHant: '預覽圖',
    AppLocale.en: 'Preview Image',
    AppLocale.ja: 'プレビュー画像',
  },
  'tapToSelectImage': {
    AppLocale.zhHans: '点击或拖入图片',
    AppLocale.zhHant: '點擊或拖入圖片',
    AppLocale.en: 'Tap or drag an image here',
    AppLocale.ja: 'タップまたは画像をドロップ',
  },
  'imageLoadFailed': {
    AppLocale.zhHans: '图片加载失败',
    AppLocale.zhHant: '圖片加載失敗',
    AppLocale.en: 'Failed to load image',
    AppLocale.ja: '画像の読み込みに失敗しました',
  },

  'importFiles': {
    AppLocale.zhHans: '导入文件',
    AppLocale.zhHant: '導入文件',
    AppLocale.en: 'Import Files',
    AppLocale.ja: 'ファイルをインポート',
  },
  'selectFiles': {
    AppLocale.zhHans: '选择文件',
    AppLocale.zhHant: '選擇文件',
    AppLocale.en: 'Select Files',
    AppLocale.ja: 'ファイルを選択',
  },
  'selectFolder': {
    AppLocale.zhHans: '选择文件夹',
    AppLocale.zhHant: '選擇文件夾',
    AppLocale.en: 'Select Folder',
    AppLocale.ja: 'フォルダを選択',
  },
  'dragHint': {
    AppLocale.zhHans: '也可拖入文件或文件夹到此处',
    AppLocale.zhHant: '也可拖入文件或文件夾到此處',
    AppLocale.en: 'Or drag files/folders here',
    AppLocale.ja: 'ファイルやフォルダをここにドロップ',
  },
};
