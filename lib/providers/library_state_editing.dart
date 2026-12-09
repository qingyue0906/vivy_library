part of 'library_state.dart';

/// 项目/文件夹的创建、批量编辑、重命名等写操作。
extension LibraryStateEditing on LibraryState {
  Future<String?> createItem({
    required String parentPath,
    required String folderName,
    required ItemInfo info,
    Uint8List? croppedImage,
    List<String> importedPaths = const [],
  }) async {
    if (!canEdit) return null;
    final safeName = folderName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    String itemPath = '$parentPath${Platform.pathSeparator}$safeName';
    if (Directory(itemPath).existsSync()) {
      int counter = 1;
      do {
        itemPath = '$parentPath${Platform.pathSeparator}${safeName}_$counter';
        counter++;
      } while (Directory(itemPath).existsSync());
    }
    try {
      await Directory(itemPath).create(recursive: true);
      ItemInfo finalInfo = ItemInfoWriter.ensureUuid(info);
      if (croppedImage != null) {
        final previewFile = File(
          '$itemPath${Platform.pathSeparator}preview.png',
        );
        await previewFile.writeAsBytes(croppedImage);
        finalInfo = finalInfo.copyWith(preview: 'preview.png');
      }
      await ItemInfoWriter.write(itemPath, finalInfo);
      if (importedPaths.isNotEmpty) {
        startCopy("Copying ${importedPaths.length} item(s)...");
        await FileImportService.copyAll(
          importedPaths,
          itemPath,
          onProgress: updateCopyProgress,
        );
        showCopyComplete("Copy complete");
      }
      await rescan();
      return itemPath;
    } catch (e) {
      debugPrint('createItem error: $e');
      return null;
    }
  }

  /// 保存文件夹（CategoryNode）的 info.json。返回 define 是否变化（需重扫）。
  Future<bool> saveFolderInfo(String folderPath, ItemInfo newInfo) async {
    if (!canEdit) return false;
    final finalInfo = ItemInfoWriter.ensureUuid(newInfo);
    await ItemInfoWriter.write(folderPath, finalInfo);

    // 更新树中的节点 info
    final node = _categoryRoot.findByPath(folderPath);
    final defineChanged = node?.info?.define != finalInfo.define;
    if (node != null) {
      _categoryRoot = _updateFolderInfoInTree(
        _categoryRoot,
        folderPath,
        finalInfo,
      );
    }
    _selection.replaceSelectedFolder(
      folderPath,
      _categoryRoot.findByPath(folderPath),
    );
    _bumpDataVersion();
    _notify();
    return defineChanged;
  }

  /// 递归更新树中某节点 info（不可变树需重建根）。
  CategoryNode _updateFolderInfoInTree(
    CategoryNode node,
    String targetPath,
    ItemInfo newInfo,
  ) {
    if (node.path == targetPath) {
      return node.copyWith(info: newInfo);
    }
    final newSubDirs = node.subDirs
        .map((sub) => _updateFolderInfoInTree(sub, targetPath, newInfo))
        .toList();
    return node.copyWith(subDirs: newSubDirs);
  }

  /// 批量编辑：对所有选中项应用同一批字段变更。
  /// 列表字段（tags/classes/references）支持 overwrite/append/remove 模式。
  /// 返回是否有 define 变化（需要重扫）。
  Future<bool> batchEditItems({
    required List<String> itemPaths,
    String? description,
    String? creator,
    String? type,
    String? contentRating,
    int? rating,
    List<String>? tags,
    List<String>? classes,
    List<String>? references,
    String? define,
    String? preview,
    bool? star,
    String classMode = 'overwrite',
    String tagsMode = 'overwrite',
    String referenceMode = 'overwrite',
  }) async {
    if (!canEdit) return false;
    bool anyDefineChanged = false;

    for (final path in itemPaths) {
      final index = _allItems.indexWhere((e) => e.path == path);
      if (index == -1) continue;
      final oldItem = _allItems[index];
      // 与单编辑一致：先取当前有效 info（父级继承 + 硬编码保底）作为底稿，
      // 再应用批量修改，避免把未勾选的继承值改回默认哨兵值。
      final base = effectiveInfo(oldItem);

      if (base.define != (define ?? base.define)) {
        anyDefineChanged = true;
      }

      ItemInfo newInfo = base.copyWith(
        description: description,
        creator: creator,
        type: type,
        contentRating: contentRating,
        rating: rating,
        tags: _mergeList(base.tags, tags, tagsMode),
        classes: _mergeList(base.classes, classes, classMode),
        references: _mergeReferences(
          base.references,
          references,
          referenceMode,
        ),
        define: define,
        preview: preview,
        star: star,
      );

      newInfo = ItemInfoWriter.ensureUuid(newInfo);
      await ItemInfoWriter.write(path, newInfo);

      _allItems[index] = LibraryItem(
        category: oldItem.category,
        categoryPath: oldItem.categoryPath,
        folderName: oldItem.folderName,
        path: oldItem.path,
        info: newInfo,
        previewPath: oldItem.previewPath,
        sizeInBytes: oldItem.sizeInBytes,
        modifiedTime: oldItem.modifiedTime,
        subprojects: oldItem.subprojects,
        subprojectsTruncated: oldItem.subprojectsTruncated,
      );

      _selection.replaceSelectedItem(_allItems[index]);
    }
    _rebuildUuidIndex();
    _bumpDataVersion();
    _notify();
    return anyDefineChanged;
  }

  /// 批量编辑文件夹：与 batchEditItems 字段对齐，用于多选文件夹卡片后的批量编辑。
  Future<bool> batchEditFolders({
    required List<String> folderPaths,
    String? description,
    String? creator,
    String? type,
    String? contentRating,
    int? rating,
    List<String>? tags,
    List<String>? classes,
    List<String>? references,
    String? define,
    String? preview,
    bool? star,
    String classMode = 'overwrite',
    String tagsMode = 'overwrite',
    String referenceMode = 'overwrite',
  }) async {
    if (!canEdit) return false;
    bool anyDefineChanged = false;

    for (final path in folderPaths) {
      final node = _categoryRoot.findByPath(path);
      final base = node?.info ?? ItemInfo.defaults(_baseName(path));

      if (base.define != (define ?? base.define)) {
        anyDefineChanged = true;
      }

      ItemInfo newInfo = base.copyWith(
        description: description,
        creator: creator,
        type: type,
        contentRating: contentRating,
        rating: rating,
        tags: _mergeList(base.tags, tags, tagsMode),
        classes: _mergeList(base.classes, classes, classMode),
        references: _mergeReferences(
          base.references,
          references,
          referenceMode,
        ),
        define: define,
        preview: preview,
        star: star,
      );

      newInfo = ItemInfoWriter.ensureUuid(newInfo);
      await ItemInfoWriter.write(path, newInfo);

      _categoryRoot = _updateFolderInfoInTree(_categoryRoot, path, newInfo);

      _selection.replaceSelectedFolder(path, _categoryRoot.findByPath(path));
    }
    _bumpDataVersion();
    _notify();
    return anyDefineChanged;
  }

  List<String> _mergeList(
    List<String> oldList,
    List<String>? newList,
    String mode,
  ) {
    if (newList == null) return oldList;
    switch (mode) {
      case 'overwrite':
        return newList;
      case 'append':
        return newList.isEmpty ? oldList : {...oldList, ...newList}.toList();
      case 'remove':
        return newList.isEmpty
            ? oldList
            : oldList.where((e) => !newList.contains(e)).toList();
      default:
        return oldList;
    }
  }

  List<String> _mergeReferences(
    List<String> oldList,
    List<String>? newList,
    String mode,
  ) {
    if (newList == null) return oldList;

    List<String> normalized(Iterable<String> values) {
      final result = <String>[];
      final seen = <String>{};
      for (final raw in values) {
        final value = raw.trim();
        if (value.isEmpty || !seen.add(value)) continue;
        result.add(value);
      }
      return result;
    }

    switch (mode) {
      case 'overwrite':
        return normalized(newList);
      case 'append':
        return normalized([...oldList, ...newList]);
      case 'remove':
        final removeKeys = newList.map((e) => e.trim()).toSet();
        return oldList.where((e) => !removeKeys.contains(e)).toList();
      default:
        return oldList;
    }
  }

  void _rebuildUuidIndex() {
    _itemByUuid = {
      for (final item in _allItems)
        if (item.info.uuid != null && item.info.uuid!.isNotEmpty)
          item.info.uuid!: item,
    };
    // 同步构建反向引用索引：遍历每个项目的 references，把该项目登记为
    // 目标 uuid 的“引用者”。子项目不参与主库反向索引。
    final referrers = <String, List<LibraryItem>>{};
    for (final item in _allItems) {
      final seen = <String>{};
      for (final uuid in item.info.references) {
        if (uuid.isEmpty || !seen.add(uuid)) continue;
        referrers.putIfAbsent(uuid, () => []).add(item);
      }
    }
    _referrersByUuid = referrers;
  }

  /// 重命名项目文件夹内的某个文件或子文件夹，重命名后刷新文件面板
  Future<String?> renameFile(String oldPath, String newName) async {
    if (!canEdit) return Strings.t('snapshotNotSupported');
    try {
      final sep = oldPath.contains('\\') ? '\\' : '/';
      final dirParts = oldPath.split(sep);
      final parentDir = dirParts.take(dirParts.length - 1).join(sep);
      final newPath = '$parentDir$sep$newName';
      final type = await FileSystemEntity.type(oldPath);
      if (type == FileSystemEntityType.directory) {
        await Directory(oldPath).rename(newPath);
      } else {
        await File(oldPath).rename(newPath);
      }
      // 更新缓存中的文件条目（直接文件）
      if (type != FileSystemEntityType.directory) {
        final node = _categoryRoot.findByPath(parentDir);
        if (node != null) {
          final idx = node.files.indexWhere((f) => f.path == oldPath);
          if (idx != -1) {
            final old = node.files[idx];
            node.files[idx] = DirectFile(
              path: newPath,
              name: newName,
              sizeInBytes: old.sizeInBytes,
              modifiedTime: old.modifiedTime,
            );
          }
        }
      }
      _bumpDataVersion();
      _notify();
      return null;
    } catch (e) {
      return e.toString();
    }
  }
}
