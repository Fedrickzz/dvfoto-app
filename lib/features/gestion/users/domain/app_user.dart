class AppUser {
  const AppUser({required this.email, this.password = '', this.uid});

  final String? uid;
  final String email;
  final String password;
}
