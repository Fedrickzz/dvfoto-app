import 'package:flutter/material.dart';

import 'package:dvfoto_app/features/gestion/users/domain/app_user.dart';

class UserListItem extends StatelessWidget {
  const UserListItem({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person_outline)),
        title: Text(user.email),
        subtitle: const Text('Perfil sincronizado con Firebase'),
      ),
    );
  }
}
