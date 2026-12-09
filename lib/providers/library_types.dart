/// 库查询与排序使用的共享类型。
///
/// 这些类型原先定义在 `library_state.dart` 中；抽到独立文件后，
/// `LibraryQuery` 与 `LibraryState` 都能引用，避免循环依赖。
enum SortField { name, size, date }

enum SortOrder { ascending, descending }

/// class 导航中的“全部”。
const String kAllClass = '__all__';

/// class 导航中的“未分类”。
const String kUnclassified = '__unclass__';
