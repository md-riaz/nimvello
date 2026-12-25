import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

/// Flags calls to GetX listener registration functions (`ever`, `once`,
/// `debounce`, `interval`) made inside a Widget's `build()` method or inside a
/// widget builder, such as that of `Builder` or `Obx`.
///
/// Each call to `build()` registers a new listener without removing the
/// previous one, causing memory leaks and duplicate callbacks that compound
/// on every rebuild.
///
/// ## Wrong
/// ```dart
/// @override
/// Widget build(BuildContext context) {
///   ever(controller.error, (v) => showSnackbar(v)); // new listener every build
///   return ...;
/// }
/// ```
///
/// ## Correct
/// ```dart
/// @override
/// void onInit() {
///   super.onInit();
///   ever(error, (v) { if ((v as String).isNotEmpty) Nimvello.feedback.error(v); });
/// }
/// ```
class EverInWidgetBuild extends AnalysisRule {
  EverInWidgetBuild()
    : super(name: _code.lowerCaseName, description: _code.problemMessage);

  static const _code = LintCode(
    'ever_in_widget_build',

    "GetX listener '{0}' registered inside build() — a new listener is "
        'added on every rebuild, causing memory leaks and duplicate callbacks.',
    correctionMessage:
        'Move ever/once/debounce/interval calls to onInit() '
        'and cancel subscriptions in onClose().',
    severity: DiagnosticSeverity.ERROR,
  );

  @override
  DiagnosticCode get diagnosticCode => _code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this);
    registry.addMethodInvocation(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final EverInWidgetBuild rule;
  static const _listenerFunctions = {'ever', 'once', 'debounce', 'interval'};

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (!_listenerFunctions.contains(name)) return;
    // Only GetX's workers: an app can have its own `once` or `interval`.
    final uri = node.methodName.element?.library?.uri.toString() ?? '';
    if (!uri.startsWith('package:get/')) return;
    if (_runsOnEveryBuild(node)) {
      rule.reportAtNode(node, arguments: [name]);
    }
  }

  static bool _runsOnEveryBuild(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodDeclaration) {
        return current.name.lexeme == 'build';
      }
      if (current is FunctionDeclaration) return false;
      if (current is FunctionExpression) {
        // A widget builder runs as part of a build. Any other closure, such as
        // an event handler, is a different scope.
        return _isWidgetBuilder(current);
      }
      current = current.parent;
    }
    return false;
  }

  static bool _isWidgetBuilder(FunctionExpression node) {
    final parent = node.parent;
    final Argument argument = parent is NamedArgument ? parent : node;
    final name = argument.correspondingParameter?.name ?? '';
    if (!name.endsWith('builder') && !name.endsWith('Builder')) return false;
    final call = argument.parent?.parent;
    if (call is InstanceCreationExpression &&
        call.constructorName.type.name.lexeme == 'Obx') {
      return true;
    }
    final first = node.parameters?.parameters.firstOrNull;
    return first?.declaredFragment?.element.type.element?.name ==
        'BuildContext';
  }
}
