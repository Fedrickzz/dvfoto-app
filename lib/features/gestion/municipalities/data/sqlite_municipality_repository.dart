import 'package:dvfoto_app/features/gestion/municipalities/data/municipality_local_store.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality_repository.dart';

class SqliteMunicipalityRepository implements MunicipalityRepository {
  const SqliteMunicipalityRepository({
    this.localStore = const MunicipalityLocalStore(),
  });

  final MunicipalityLocalStore localStore;

  @override
  Future<List<Municipality>> loadMunicipalities() {
    return localStore.loadMunicipalities();
  }

  @override
  Stream<List<Municipality>> watchMunicipalities() {
    return Stream.fromFuture(loadMunicipalities());
  }

  @override
  Future<List<Municipality>> loadActiveMunicipalities() {
    return localStore.loadActiveMunicipalities();
  }

  @override
  Stream<List<Municipality>> watchActiveMunicipalities() {
    return Stream.fromFuture(loadActiveMunicipalities());
  }

  @override
  Future<Municipality> createMunicipality(Municipality municipality) {
    return localStore.createMunicipality(municipality);
  }

  @override
  Future<void> saveMunicipalities(List<Municipality> municipalities) {
    return localStore.saveMunicipalities(municipalities);
  }

  @override
  Future<void> updateMunicipality({
    required String municipalityId,
    required Municipality updatedMunicipality,
  }) {
    return localStore.updateMunicipality(
      municipalityId: municipalityId,
      updatedMunicipality: updatedMunicipality,
    );
  }

  @override
  Future<void> deleteMunicipalityPermanently(String municipalityId) {
    return localStore.deleteMunicipalityPermanently(municipalityId);
  }
}
