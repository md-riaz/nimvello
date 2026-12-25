import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'ui_file.dart';

class HardcodedUiColor extends AnalysisRule {
  HardcodedUiColor()
    : super(name: _code.lowerCaseName, description: _code.problemMessage);

  static const _code = LintCode(
    'hardcoded_ui_color',
    'Avoid hardcoded UI colors.',
    correctionMessage:
        'Use Theme.of(context).colorScheme or StatusColors.of(context).',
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
    registry.addPrefixedIdentifier(this, visitor);
    registry.addInstanceCreationExpression(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.context);

  final HardcodedUiColor rule;
  final RuleContext context;

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (!isUiFile(context.currentUnit!.file.path, includeModules: true)) return;
    if (node.prefix.name == 'Colors' && node.identifier.name != 'transparent') {
      rule.reportAtNode(node);
    }
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (!isUiFile(context.currentUnit!.file.path, includeModules: true)) return;
    if (node.constructorName.type.name.lexeme != 'Color' ||
        node.constructorName.name != null ||
        node.argumentList.arguments.length != 1) {
      return;
    }
    final argument = node.argumentList.arguments.single.argumentExpression;
    if (argument is IntegerLiteral &&
        argument.literal.lexeme.toLowerCase().startsWith('0x')) {
      rule.reportAtNode(node);
    }
  }
}
