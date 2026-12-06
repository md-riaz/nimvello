import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

/// Flags calls to GetX listener registration functions (`ever`, `once`,
/// `debounce`, `interval`) made directly inside a Widget's `build()` method.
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
    registry.addFunctionExpressionInvocation(this, visitor);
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
    if (_isInsideBuildMethod(node)) {
      rule.reportAtNode(node, arguments: [name]);
    }
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    // Handles bare `ever(...)` calls (top-level function, not method)
    final function = node.function;
    if (function is! SimpleIdentifier) return;
    final name = function.name;
    if (!_listenerFunctions.contains(name)) return;
    if (_isInsideBuildMethod(node)) {
      rule.reportAtNode(node, arguments: [name]);
    }
  }

  static bool _isInsideBuildMethod(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is MethodDeclaration) {
        return current.name.lexeme == 'build';
      }
      // Stop if we enter a nested function or closure — that's a different scope.
      if (current is FunctionExpression || current is FunctionDeclaration) {
        return false;
      }
      current = current.parent;
    }
    return false;
  }
}
