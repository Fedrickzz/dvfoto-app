import 'package:flutter/material.dart';

import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';

class MunicipalityListItem extends StatelessWidget {
  const MunicipalityListItem({
    super.key,
    required this.municipality,
    this.onTap,
  });

  final Municipality municipality;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isPendingSync = municipality.syncStatus != 'synced';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        leading: const CircleAvatar(child: Icon(Icons.map_outlined)),
        title: Text(municipality.name),
        subtitle: Text(
          isPendingSync
              ? '${municipality.geoJsonFileName} - Pendiente de sincronizar'
              : municipality.geoJsonFileName,
        ),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right),
      ),
    );
  }
}
