import 'package:nimvello_auth/nimvello_auth.dart';

/// What a SIP stack reports about the registration.
enum SipState { registering, registered, unreachable, forbidden }

/// Stands in for a SIP stack: REGISTER with digest authentication, no HTTP and
/// no token.
class FakeSipStack {
  String password = 'secret';
  bool reachable = true;
  final log = <String>[];
  void Function(SipState state)? onState;

  Future<SipState> register(String address, String password) async {
    log.add('REGISTER $address');
    report(SipState.registering);
    await Future<void>.delayed(Duration.zero);
    final answer = !reachable
        ? SipState.unreachable
        : password == this.password
        ? SipState.registered
        : SipState.forbidden;
    report(answer);
    return answer;
  }

  Future<void> unregister() async => log.add('UNREGISTER');

  void report(SipState state) => onState?.call(state);
}

class SipCredentials {
  const SipCredentials(this.address, this.password);

  final String address;
  final String password;
}

class SipAccount with NoAccessControl {
  SipAccount(this.address);

  final String address;

  @override
  Map<String, dynamic> toJson() => {'id': address};
}

base class SipAuthDriver extends AuthDriver {
  SipAuthDriver(this.stack);

  final FakeSipStack stack;

  @override
  Authenticatable parsePrincipal(Map<String, dynamic> json) =>
      SipAccount(json['id'] as String);

  @override
  Future<AuthResult> signIn(Object credentials, AuthSink sink) async {
    final SipCredentials(:address, :password) = credentials as SipCredentials;
    _listen(sink);
    final answer = await stack.register(address, password);
    if (answer != SipState.registered) {
      throw StateError('Registration failed: ${answer.name}.');
    }
    return AuthSuccess(
      AuthSession(principal: SipAccount(address), secret: password),
    );
  }

  /// Local only, so that the app starts at once and also without a network.
  @override
  Future<AuthSession?> restore(AuthSession saved) async =>
      saved.secret == null ? null : saved;

  @override
  Future<void> resume(AuthSession session, AuthSink sink) async {
    _listen(sink);
    final account = session.principal as SipAccount;
    await stack.register(account.address, session.secret!);
  }

  @override
  Future<void> signOut(AuthSession session, {required bool revoke}) async {
    stack.onState = null;
    if (revoke) await stack.unregister();
  }

  void _listen(AuthSink sink) {
    stack.onState = (state) => switch (state) {
      SipState.registering => sink.link(AuthLink.connecting),
      SipState.registered => sink.link(AuthLink.connected),
      // A registration that lapses or gets no answer is tried again by the
      // stack. The user stays signed in.
      SipState.unreachable => sink.link(AuthLink.degraded),
      SipState.forbidden => sink.end(AuthEnd.rejected),
    };
  }
}
