import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';

abstract class MunicipalityRepository {
  Future<List<Municipality>> loadMunicipalities();

  Stream<List<Municipality>> watchMunicipalities();

  Future<List<Municipality>> loadActiveMunicipalities();

  Stream<List<Municipality>> watchActiveMunicipalities();

  Future<Municipality> createMunicipality(Municipality municipality);

  Future<void> saveMunicipalities(List<Municipality> municipalities);

  Future<void> updateMunicipality({
    required String municipalityId,
    required Municipality updatedMunicipality,
  });

  Future<void> deleteMunicipalityPermanently(String municipalityId);
}
