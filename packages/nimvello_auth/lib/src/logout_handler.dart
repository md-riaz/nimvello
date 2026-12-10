abstract interface class LogoutHandler {
  Future<void> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  });
}

typedef NimvelloLogoutHandler = LogoutHandler;
