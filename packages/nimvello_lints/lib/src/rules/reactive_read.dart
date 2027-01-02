import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// Whether running [node] reads an observable, so that an `Obx` around it
/// subscribes to something.
///
/// A controller member that returns a plain type counts, because it can read an
/// observable inside. With [controllerFieldsCount] false, a plain field does
/// not: reading it runs no code.
bool hasReactiveRead(AstNode node, {bool controllerFieldsCount = true}) {
  final detector = _ReactiveReadDetector(
    node.thisOrAncestorOfType<CompilationUnit>(),
    controllerFieldsCount,
  );
  node.accept(detector);
  return detector.found;
}

/// Whether [type] is a GetX observable, such as `RxInt` or `Rx<T>`.
bool isGetxRxType(DartType? type) {
  if (type is! InterfaceType) return false;
  for (final t in [type, ...type.allSupertypes]) {
    final name = t.element.name ?? '';
    if (t.element.library.uri.toString().contains('package:get/') &&
        (name.startsWith('Rx') || name == 'GetListenable')) {
      return true;
    }
  }
  return false;
}

/// Whether [type] is a Nimvello contract whose members are documented as
/// observable. It is an interface, so no GetX base class marks it.
bool _isObservableContract(DartType? type) {
  if (type is! InterfaceType) return false;
  const contracts = {
    'PermissionService': 'package:nimvello_core/',
    'NimvelloTheme': 'package:nimvello/',
  };
  return [type, ...type.allSupertypes].any((t) {
    final library = contracts[t.element.name];
    return library != null &&
        t.element.library.uri.toString().startsWith(library);
  });
}

bool _isGetxController(DartType? type) {
  if (type is! InterfaceType) return false;
  const bases = {
    'GetxController',
    'GetxService',
    'SuperController',
    'GetLifeCycleMixin',
  };
  return [type, ...type.allSupertypes].any(
    (t) =>
        bases.contains(t.element.name) &&
        t.element.library.uri.toString().contains('package:get/'),
  );
}

class _ReactiveReadDetector extends RecursiveAstVisitor<void> {
  _ReactiveReadDetector(this.unit, this.controllerFieldsCount);

  final CompilationUnit? unit;
  final bool controllerFieldsCount;
  bool found = false;

  /// The helpers already followed, so that recursion ends.
  final Set<Element> _followed = {};

  late final Map<Element, FunctionBody> _bodies = () {
    final collector = _Declarations();
    unit?.accept(collector);
    return collector.bodies;
  }();

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Obx subscriptions are registered only by reads that happen synchronously
    // while the builder itself runs. Reads inside callbacks/closures execute
    // later and must not count.
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    final element = node.propertyName.element;
    _checkMember(
      node.realTarget.staticType,
      node.staticType,
      node.propertyName.name,
      element,
    );
    if (node.realTarget is ThisExpression) _followGetter(element);
    super.visitPropertyAccess(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    _checkMember(
      node.prefix.staticType,
      node.staticType,
      node.identifier.name,
      node.identifier.element,
    );
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final parent = node.parent;
    final isMember =
        (parent is PrefixedIdentifier && parent.identifier == node) ||
        (parent is PropertyAccess && parent.propertyName == node);
    if (!isMember) _followGetter(node.element);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.realTarget;
    _checkMember(target?.staticType, node.staticType, node.methodName.name);
    if (target == null || target is ThisExpression) {
      _followCall(node.methodName.element);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    // `count()` on an Rx returns its value. A function held in a variable can
    // read anything.
    found = true;
    super.visitFunctionExpressionInvocation(node);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    _checkMember(node.realTarget.staticType, node.staticType, null);
    super.visitIndexExpression(node);
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    // Dart does not call `==` to compare with null.
    if (node.element != null &&
        node.rightOperand is! NullLiteral &&
        isGetxRxType(node.leftOperand.staticType)) {
      found = true;
    }
    super.visitBinaryExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    if ((node.operator.type == TokenType.MINUS ||
            node.operator.type == TokenType.TILDE) &&
        isGetxRxType(node.operand.staticType)) {
      found = true;
    }
    super.visitPrefixExpression(node);
  }

  @override
  void visitInterpolationExpression(InterpolationExpression node) {
    // Interpolation calls `toString`, which reads the value.
    _checkIterated(node.expression);
    super.visitInterpolationExpression(node);
  }

  @override
  void visitSpreadElement(SpreadElement node) {
    _checkIterated(node.expression);
    super.visitSpreadElement(node);
  }

  @override
  void visitForEachPartsWithDeclaration(ForEachPartsWithDeclaration node) {
    _checkIterated(node.iterable);
    super.visitForEachPartsWithDeclaration(node);
  }

  @override
  void visitForEachPartsWithIdentifier(ForEachPartsWithIdentifier node) {
    _checkIterated(node.iterable);
    super.visitForEachPartsWithIdentifier(node);
  }

  @override
  void visitForEachPartsWithPattern(ForEachPartsWithPattern node) {
    _checkIterated(node.iterable);
    super.visitForEachPartsWithPattern(node);
  }

  void _checkIterated(Expression expression) {
    if (isGetxRxType(expression.staticType)) found = true;
  }

  void _checkMember(
    DartType? targetType,
    DartType? memberType,
    String? name, [
    Element? element,
  ]) {
    if (name == 'hashCode' || name == 'runtimeType') return;
    if (isGetxRxType(targetType)) {
      found = true;
      return;
    }
    if (!_isGetxController(targetType) && !_isObservableContract(targetType)) {
      return;
    }
    // A tear-off such as `onTap: controller.save` runs nothing.
    if (element is MethodElement) return;
    if (!controllerFieldsCount &&
        element is GetterElement &&
        element.isOriginVariable) {
      return;
    }
    if (memberType != null &&
        memberType is! DynamicType &&
        !isGetxRxType(memberType)) {
      found = true;
    }
  }

  /// Follows a getter that is declared in this file.
  void _followGetter(Element? element) {
    if (element is! GetterElement) return;
    final body = _bodies[element.baseElement];
    if (body != null && _followed.add(element.baseElement)) body.accept(this);
  }

  /// Follows a helper method or function. One whose body is in another file can
  /// read anything, except those of Dart, Flutter, and GetX.
  void _followCall(Element? element) {
    if (element is! ExecutableElement) return;
    final body = _bodies[element.baseElement];
    if (body != null) {
      if (_followed.add(element.baseElement)) body.accept(this);
      return;
    }
    final uri = element.library.uri.toString();
    if (!uri.startsWith('dart:') &&
        !uri.startsWith('package:flutter/') &&
        !uri.startsWith('package:get/')) {
      found = true;
    }
  }
}

/// The bodies of the functions, methods, and getters of a file.
class _Declarations extends RecursiveAstVisitor<void> {
  final Map<Element, FunctionBody> bodies = {};

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    final element = node.declaredFragment?.element;
    if (element != null) bodies[element] = node.functionExpression.body;
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    final element = node.declaredFragment?.element;
    if (element != null) bodies[element] = node.body;
    super.visitMethodDeclaration(node);
  }
}
