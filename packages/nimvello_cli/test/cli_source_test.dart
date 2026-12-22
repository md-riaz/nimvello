import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:test/test.dart';

String _lock({
  String url = 'https://example.com/team/nimvello.git',
  String ref = 'HEAD',
  String source = 'git',
}) =>
    '''
packages:
  args:
    dependency: transitive
    source: hosted
    version: "2.7.0"
  nimvello_cli:
    dependency: "direct main"
    description:
      path: "packages/nimvello_cli"
      ref: $ref
      resolved-ref: "0123456789abcdef0123456789abcdef01234567"
      url: "$url"
    source: $source
    version: "0.0.1"
''';

void main() {
  test('a new app takes its packages from the repository of the CLI', () {
    expect(nimvelloGitSource(_lock())!.dependency('nimvello'), '''
  nimvello:
    git:
      url: https://example.com/team/nimvello.git
      path: packages/nimvello''');
    expect(
      nimvelloGitSource(_lock(ref: 'v1.2'))!.dependency('nimvello'),
      contains('      ref: "v1.2"\n'),
    );
  });

  test('a token in the URL is not copied, an SSH user is', () {
    final web = nimvelloGitSource(
      _lock(url: 'https://me:token@example.com/nimvello.git'),
    )!;
    expect(web.url, 'https://example.com/nimvello.git');
    for (final url in [
      'git@example.com:team/nimvello.git',
      'ssh://git@example.com/team/nimvello.git',
      'file:///srv/nimvello',
    ]) {
      expect(nimvelloGitSource(_lock(url: url))!.url, url);
    }
  });

  test('other sources give no repository', () {
    for (final lock in [
      '',
      'packages: {}',
      ': : not yaml',
      _lock(source: 'hosted'),
      _lock(url: '../nimvello'),
    ]) {
      expect(nimvelloGitSource(lock), isNull);
    }
  });
}
