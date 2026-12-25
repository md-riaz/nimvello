import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'reactive_read.dart';

/// Flags any `Obx(...)` builder — arrow *or* block body — whose function
/// body contains zero detectable reactive reads on GetX `Rx` types.
///
/// ## Controller members
///
/// GetX controllers commonly expose computed getters that return plain Dart
/// types (`bool`, `int`, `String`) while internally accessing reactive fields:
///
/// ```dart
/// bool get isAuthenticated => Nimvello.auth.isAuthenticated.value;
/// ```
///
/// Static analysis cannot see through the getter boundary, so the rule treats
/// controller properties/methods returning non-Rx types as reactive reads. Bare
/// controller properties/getters returning Rx types are pass-throughs and must
/// still be followed by an Rx read such as `.value`, `.isEmpty`, or `[index]`.
/// GetX also subscribes when the builder interpolates an Rx, loops over or
/// spreads an `RxList`, uses an operator of an Rx, or calls it. A helper method,
/// function, or getter of the same file is followed; a call whose body is not in
/// the file counts as a read.
/// The `obx_missing_reactive_read` rule covers the arrow-body Rx-arg case.
///
/// ## Wrong — completely static builder
/// ```dart
/// Obx(() => const Text('Static'))
/// Obx(() {
///   final label = 'Hello';   // plain string literal, not reactive
///   return Text(label);
/// })
/// ```
///
/// ## Correct
/// ```dart
/// Obx(() => Text(controller.title.value))
/// Obx(() {
///   if (controller.items.isEmpty) return const SizedBox.shrink();
///   return ItemList(items: controller.items);
/// })
/// ```
class ObxWithNoReads extends AnalysisRule {
  ObxWithNoReads()
    : super(name: _code.lowerCaseName, description: _code.problemMessage);

  static const _code = LintCode(
    'obx_with_no_reads',

    'This Obx builder contains no reactive reads on any GetX Rx type or '
        'controller computed value — no subscription is registered and the '
        'widget will never rebuild.',
    correctionMessage:
        'Read at least one reactive property inside the builder, '
        'or remove the Obx wrapper entirely.',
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

  final ObxWithNoReads rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final typeName = node.constructorName.type.name.lexeme;
    if (typeName != 'Obx') return;

    final args = node.argumentList.arguments;
    if (args.isEmpty) return;

    final firstArg = args.first.argumentExpression;
    if (firstArg is! FunctionExpression) return;

    if (!hasReactiveRead(firstArg.body)) {
      rule.reportAtNode(node);
    }
  }
}
