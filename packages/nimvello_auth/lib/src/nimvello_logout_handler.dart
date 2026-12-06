abstract interface class NimvelloLogoutHandler {
  Future<void> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  });
}
