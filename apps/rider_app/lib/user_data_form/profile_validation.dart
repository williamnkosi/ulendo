String? validateProfileName(String? input) {
  final value = input?.trim() ?? '';
  if (value.isEmpty) return 'Name is required';
  if ((input?.length ?? 0) > 100) return 'Use at most 100 characters';
  if (!RegExp(r"^[\p{L}\p{M} '\u2019-]+$", unicode: true).hasMatch(value) ||
      !RegExp(r'\p{L}', unicode: true).hasMatch(value)) {
    return 'Enter a valid name';
  }
  return null;
}

String? validateProfilePhone(String? input) {
  final value = input?.trim() ?? '';
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if ((input?.length ?? 0) > 32 ||
      !RegExp(r'^\+?[0-9 ()-]+$').hasMatch(value) ||
      digits.length < 7 ||
      digits.length > 15) {
    return 'Enter a phone number with 7–15 digits';
  }
  return null;
}
