import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/auth/data/account_switcher.dart';

class SessionState {
  final bool loggedIn;
  final String username;
  const SessionState({this.loggedIn = false, this.username = ''});
  SessionState copyWith({bool? loggedIn, String? username}) => SessionState(
    loggedIn: loggedIn ?? this.loggedIn,
    username: username ?? this.username,
  );
}

class SessionNotifier extends StateNotifier<SessionState> {
  SessionNotifier() : super(const SessionState());
  void fakeLogin(String value) =>
      state = SessionState(loggedIn: true, username: value.trim());
  void fakeRegister(String value) => fakeLogin(value);
  void logout() => state = const SessionState();
}

final sessionProvider = StateNotifierProvider<SessionNotifier, SessionState>((ref) {
  ref.watch(authScopeProvider);
  return SessionNotifier();
});
