import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// What a command is going to do to the user's project. It is the one writer of
/// the CLI: a command only reads while it plans, then [apply] checks every
/// target and changes the project. A command that refuses, or fails while it
/// plans, has changed and printed nothing.
///
/// Reads see the planned content, so a later part of a command builds on an
/// earlier one.
class ProjectPlan {
  ProjectPlan([this.root = '.']) : _refusal = 'Nothing was changed';

  /// The plan of a [run] step: what is before it has been done already.
  ProjectPlan._after(this.root) : _refusal = 'Cannot write';

  final String _refusal;

  /// The project. Nothing is written outside it.
  final String root;

  final _steps = <void Function()>[];
  final _targets =
      <({String path, bool isDirectory, Never Function()? taken})>[];
  final _contents = <String, String>{};

  bool exists(String path) =>
      _contents.containsKey(p.canonicalize(path)) || File(path).existsSync();

  String read(String path) =>
      _contents[p.canonicalize(path)] ?? File(path).readAsStringSync();

  String readIfExists(String path) => exists(path) ? read(path) : '';

  List<int> readBytes(String path) {
    final planned = _contents[p.canonicalize(path)];
    return planned == null
        ? File(path).readAsBytesSync()
        : utf8.encode(planned);
  }

  /// What is at [path] itself; a link is not followed.
  FileSystemEntityType typeOf(String path) =>
      _contents.containsKey(p.canonicalize(path))
      ? FileSystemEntityType.file
      : FileSystemEntity.typeSync(path, followLinks: false);

  /// Creates or overwrites the file at [path].
  void write(String path, String content) => _write(path, content, null);

  /// Creates the file at [path]. If something is there, [apply] calls [taken],
  /// which refuses the command.
  void create(String path, String content, {required Never Function() taken}) =>
      _write(path, content, taken);

  void _write(String path, String content, Never Function()? taken) {
    _targets.add((path: path, isDirectory: false, taken: taken));
    _contents[p.canonicalize(path)] = content;
    _steps.add(() {
      final file = File(path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    });
  }

  void createDirectory(String path) {
    _targets.add((path: path, isDirectory: true, taken: null));
    _steps.add(() => Directory(path).createSync(recursive: true));
  }

  /// Copies [from], which may be outside the project, to [to].
  void copy(String from, String to) {
    _targets.add((path: to, isDirectory: false, taken: null));
    _steps.add(() => File(from).copySync(to));
  }

  /// Prints [message] when the plan has got that far.
  void say(String message) => _steps.add(() => stdout.writeln(message));

  /// Runs [step] after what is planned before it: for an external process,
  /// which cannot be rolled back, and for the changes to what it left behind.
  /// Those go into the plan that [step] gets, which is applied right after it.
  void run(void Function(ProjectPlan next) step) => _steps.add(() {
    final next = ProjectPlan._after(root);
    step(next);
    next.apply();
  });

  /// Checks every target, and only then carries out the plan.
  void apply() {
    _validate();
    for (final step in _steps) {
      step();
    }
  }

  /// Why a file cannot be written at [path], or `null` when it can. For a file
  /// that a command can do without: it says so instead of being refused.
  String? blocker(String path) => _blocker(path, isDirectory: false);

  void _validate() {
    for (final (:path, :isDirectory, :taken) in _targets) {
      if (taken != null &&
          FileSystemEntity.typeSync(path, followLinks: false) !=
              FileSystemEntityType.notFound) {
        taken();
      }
      final reason = _blocker(path, isDirectory: isDirectory);
      if (reason != null) _refuse(reason, path);
    }
  }

  String? _blocker(String path, {required bool isDirectory}) {
    var parent = p.dirname(p.absolute(path));
    while (FileSystemEntity.typeSync(parent) == FileSystemEntityType.notFound) {
      if (parent == p.dirname(parent)) break;
      parent = p.dirname(parent);
    }
    if (!FileSystemEntity.isDirectorySync(parent)) {
      return '$parent is not a directory';
    }
    try {
      final project = _realPath(root);
      final target = _realPath(path);
      if (!p.equals(project, target) && !p.isWithin(project, target)) {
        return 'it leads outside the project, to $target';
      }
      final type = FileSystemEntity.typeSync(path);
      if (type == FileSystemEntityType.notFound) {
        // Only creating something tells whether the directory allows it.
        Directory(parent).createTempSync('.nimvello_').deleteSync();
        return null;
      }
      if (isDirectory != (type == FileSystemEntityType.directory)) {
        return isDirectory
            ? 'a file is in the way'
            : 'a directory is in the way';
      }
      // Opening to append changes nothing, and fails on a read-only file.
      if (!isDirectory) File(path).openSync(mode: FileMode.append).closeSync();
      return null;
    } on FileSystemException catch (error) {
      return 'it cannot be written (${error.osError?.message ?? error.message})';
    }
  }

  Never _refuse(String reason, String path) =>
      throw FileSystemException('$_refusal, because $reason', path);

  /// [path] with the links in its existing part resolved.
  static String _realPath(String path) {
    final absolute = p.normalize(p.absolute(path));
    if (FileSystemEntity.typeSync(absolute, followLinks: false) !=
        FileSystemEntityType.notFound) {
      return Link(absolute).resolveSymbolicLinksSync();
    }
    final parent = p.dirname(absolute);
    if (parent == absolute) return absolute;
    return p.join(_realPath(parent), p.basename(absolute));
  }
}
