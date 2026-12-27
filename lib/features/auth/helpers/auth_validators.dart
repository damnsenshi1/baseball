import 'dart:core';

enum PasswordStrength { veryWeak, weak, medium, strong, veryStrong }

class AuthValidators {
  static final RegExp _usernamePattern = RegExp(r'^[A-Za-z0-9._]{3,20}$');
  static final RegExp _emailPattern = RegExp(r"^[^@\s]+@[^@\s]+\.[^@\s]+");
  static final RegExp _upperCase = RegExp(r'[A-ZÇĞİÖŞÜ]');
  static final RegExp _lowerCase = RegExp(r'[a-zçğıöşü]');
  static final RegExp _digit = RegExp(r'\d');
  static final RegExp _special = RegExp(r'[!@#\$%\^&*(),.?\\":{}|<>]');

  static String normalizeUsername(String username) {
    return username
        .trim()
        .replaceAll('İ', 'i')
        .replaceAll('I', 'ı')
        .replaceAll('Ş', 'ş')
        .replaceAll('Ğ', 'ğ')
        .replaceAll('Ü', 'ü')
        .replaceAll('Ö', 'ö')
        .replaceAll('Ç', 'ç')
        .toLowerCase();
  }

  static String? validateDisplayName(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'Görünen ad boş olamaz.';
    }
    if (trimmed.length < 2) {
      return 'Görünen ad en az 2 karakter olmalıdır.';
    }
    return null;
  }

  static String? validateUsername(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'Kullanıcı adı boş olamaz.';
    }
    if (trimmed.length < 3 || trimmed.length > 20) {
      return 'Kullanıcı adı 3-20 karakter arasında olmalıdır.';
    }
    if (trimmed.contains(' ')) {
      return 'Kullanıcı adı boşluk içeremez.';
    }
    if (!_usernamePattern.hasMatch(trimmed)) {
      return 'Sadece harf, rakam, nokta ve alt çizgi kullanabilirsiniz.';
    }
    return null;
  }

  static String? validateEmail(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'E-posta boş olamaz.';
    }
    if (!_emailPattern.hasMatch(trimmed)) {
      return 'Geçerli bir e-posta adresi girin.';
    }
    return null;
  }

  static String? validatePassword(String value) {
    if (value.isEmpty) {
      return 'Şifre boş olamaz.';
    }
    if (!hasMinLength(value)) {
      return 'Şifre en az 8 karakter olmalıdır.';
    }
    if (!hasUpperCase(value)) {
      return 'En az bir büyük harf içermelidir.';
    }
    if (!hasLowerCase(value)) {
      return 'En az bir küçük harf içermelidir.';
    }
    if (!hasDigit(value)) {
      return 'En az bir rakam içermelidir.';
    }
    if (!hasSpecial(value)) {
      return 'En az bir özel karakter içermelidir.';
    }
    return null;
  }

  static String? validatePasswordConfirmation(
    String password,
    String confirmation,
  ) {
    if (confirmation.isEmpty) {
      return 'Şifre tekrar alanı boş olamaz.';
    }
    if (password != confirmation) {
      return 'Şifreler eşleşmiyor.';
    }
    return null;
  }

  static bool hasMinLength(String value) => value.length >= 8;
  static bool hasUpperCase(String value) => _upperCase.hasMatch(value);
  static bool hasLowerCase(String value) => _lowerCase.hasMatch(value);
  static bool hasDigit(String value) => _digit.hasMatch(value);
  static bool hasSpecial(String value) => _special.hasMatch(value);

  static bool isPasswordStrong(String password) {
    return hasMinLength(password) &&
        hasUpperCase(password) &&
        hasLowerCase(password) &&
        hasDigit(password) &&
        hasSpecial(password);
  }

  static PasswordStrength passwordStrength(String password) {
    var score = 0;
    if (hasMinLength(password)) score++;
    if (hasUpperCase(password)) score++;
    if (hasLowerCase(password)) score++;
    if (hasDigit(password)) score++;
    if (hasSpecial(password)) score++;

    if (score <= 1) return PasswordStrength.veryWeak;
    if (score == 2) return PasswordStrength.weak;
    if (score == 3) return PasswordStrength.medium;
    if (score == 4) return PasswordStrength.strong;
    return PasswordStrength.veryStrong;
  }
}
