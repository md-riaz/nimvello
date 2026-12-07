import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

/// Flags `Obx(() => Widget(rxField))` arrow-function bodies that pass an
/// Rx-typed value to a child widget constructor without reading `.value`
/// (or any delegated property such as `.isEmpty`, `.length`) anywhere in
/// the builder scope.
///
/// When no reactive property is read inside an Obx builder, GetX registers
/// no subscription and throws an "improper use" error.  In release mode the
/// Obx becomes an ErrorWidget that claims infinite height, collapsing any
/// sibling [Expanded] child to zero — producing a blank grey area.
///
/// ## Wrong
/// ```dart
/// Obx(() => NimvelloAttachmentStrip(attachments: controller.attachments))
/// ```
///
/// ## Correct
/// ```dart
/// Obx(() {
///   if (controller.attachments.isEmpty) return const SizedBox.shrink();
///   return NimvelloAttachmentStrip(attachments: controller.attachments);
/// })
/// ```
class ObxMissingReactiveRead extends AnalysisRule {
  ObxMissingReactiveRead()
    : super(name: _code.lowerCaseName, description: _code.problemMessage);

  static const _code = LintCode(
    'obx_missing_reactive_read',

    'An Rx-typed value is passed to a widget inside an Obx arrow-function '
        'body without any reactive property read (.value, .isEmpty, etc.). '
        'No subscription is registered — the widget will never rebuild.',
    correctionMessage:
        'Use a block body and guard with a reactive read (e.g. .isEmpty) '
        'before passing the Rx object to the child widget.',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  DiagnosticCode get diagnosticCode => _code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this);
    registry.addInstanceCreationExpression(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final ObxMissingReactiveRead rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    // Only care about Obx(...) construction.
    final typeName = node.constructorName.type.name.lexeme;
    if (typeName != 'Obx') return;

    final args = node.argumentList.arguments;
    if (args.isEmpty) return;

    // Builder is the first positional argument.
    final firstArg = args.first.argumentExpression;

    if (firstArg is! FunctionExpression) return;

    // Only flag arrow (expression) bodies — block bodies are assumed to
    // guard subscriptions explicitly.
    final body = firstArg.body;
    if (body is! ExpressionFunctionBody) return;

    // The expression must be a widget constructor call.
    final expr = body.expression;
    if (expr is! InstanceCreationExpression) return;

    for (final arg in expr.argumentList.arguments) {
      final valueExpr = arg.argumentExpression;
      final type = valueExpr.staticType;
      if (type != null && _isGetxRxType(type)) {
        rule.reportAtNode(valueExpr);
      }
    }
  }

  static bool _isGetxRxType(DartType type) {
    final element = type.element;
    if (element == null) return false;
    final name = element.name ?? '';
    if (!name.startsWith('Rx') && name != 'GetListenable') return false;
    final uri = element.library?.uri.toString() ?? '';
    return uri.contains('package:get/');
  }
}
