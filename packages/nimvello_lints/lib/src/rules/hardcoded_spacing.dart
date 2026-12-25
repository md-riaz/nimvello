import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'ui_file.dart';

class HardcodedSpacing extends AnalysisRule {
  HardcodedSpacing()
    : super(name: _code.lowerCaseName, description: _code.problemMessage);

  static const _code = LintCode(
    'hardcoded_spacing',
    'Avoid hardcoded UI spacing.',
    correctionMessage: 'Use DesignTokens.of(context).',
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  DiagnosticCode get diagnosticCode => _code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this, context);
    registry.addInstanceCreationExpression(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.context);

  final HardcodedSpacing rule;
  final RuleContext context;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (!isUiFile(context.currentUnit!.file.path)) return;
    final type = node.constructorName.type.name.lexeme;
    final constructor = node.constructorName.name?.name;
    final edgeInsets =
        type == 'EdgeInsets' &&
        {'all', 'symmetric', 'only'}.contains(constructor);
    final sizedBox = type == 'SizedBox' && constructor == null;
    if (!edgeInsets && !sizedBox) return;
    for (final argument in node.argumentList.arguments) {
      if (sizedBox &&
          (argument is! NamedArgument ||
              !{'width', 'height'}.contains(argument.name.lexeme))) {
        continue;
      }
      final value = argument.argumentExpression;
      final literal = value is PrefixExpression && value.operator.lexeme == '-'
          ? value.operand
          : value;
      if ((literal is IntegerLiteral && literal.value != 0) ||
          (literal is DoubleLiteral && literal.value != 0)) {
        rule.reportAtNode(value);
      }
    }
  }
}
