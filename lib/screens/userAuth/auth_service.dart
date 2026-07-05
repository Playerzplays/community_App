import 'package:firebase_auth/firebase_auth.dart';
import '../../services/bookmark_service.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Future<User?> signInWithEmailAndPassword(String email, String password) async {
    final UserCredential result = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    // Clear bookmark cache so the new user's bookmarks load fresh
    BookmarkService.clearCache();
    return result.user;
  }

  Future<User?> createUserWithEmailAndPassword(String email, String password) async {
    final UserCredential result = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    BookmarkService.clearCache();
    return result.user;
  }

  Future<void> signOut() async {
    // Clear bookmark cache before signing out so the next user starts fresh
    BookmarkService.clearCache();
    await _auth.signOut();
  }

  Future<void> sendPasswordResetEmail(String email) async {
    await _auth.sendPasswordResetEmail(email: email);
  }

  Future<void> updatePassword(String newPassword) async {
    final User? user = _auth.currentUser;
    if (user == null) return;

    try {
      await user.updatePassword(newPassword);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        await _auth.signOut();
      }
      rethrow;
    }
  }

  Future<void> deleteUser() async {
    final User? user = _auth.currentUser;
    if (user == null) return;

    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        await _auth.signOut();
      }
      rethrow;
    }
  }

  Stream<User?> get user {
    return _auth.authStateChanges();
  }
}