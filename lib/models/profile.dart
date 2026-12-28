import 'json_values.dart';

enum ProfileCategory { odoo, general }

class Profile {
  final String id;
  final String name;
  final ProfileCategory category;
  final String venvPath;
  final String odooBinPath;
  final String odooSourcePath;
  final int odooVersion;
  final bool createAddons;
  final bool createThirdPartyAddons;
  final bool createConfigDir;
  // DB connection
  final String dbHost;
  final int dbPort;
  final String dbUser;
  final String dbPassword;
  final String dbSslmode;

  const Profile({
    required this.id,
    required this.name,
    this.category = ProfileCategory.odoo,
    required this.venvPath,
    required this.odooBinPath,
    this.odooSourcePath = '',
    this.odooVersion = 17,
    this.createAddons = true,
    this.createThirdPartyAddons = true,
    this.createConfigDir = true,
    this.dbHost = 'localhost',
    this.dbPort = 5432,
    this.dbUser = 'odoo',
    this.dbPassword = '',
    this.dbSslmode = 'prefer',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category.name,
        'venvPath': venvPath,
        'odooBinPath': odooBinPath,
        'odooSourcePath': odooSourcePath,
        'odooVersion': odooVersion,
        'createAddons': createAddons,
        'createThirdPartyAddons': createThirdPartyAddons,
        'createConfigDir': createConfigDir,
        'dbHost': dbHost,
        'dbPort': dbPort,
        'dbUser': dbUser,
        'dbPassword': dbPassword,
        'dbSslmode': dbSslmode,
      };

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        category: ProfileCategory.values.firstWhere(
          (e) => e.name == json['category'],
          orElse: () => ProfileCategory.odoo,
        ),
        venvPath: (json['venvPath'] ?? '').toString(),
        odooBinPath: (json['odooBinPath'] ?? '').toString(),
        odooSourcePath: (json['odooSourcePath'] ?? '').toString(),
        odooVersion: intOf(json['odooVersion']) ?? 17,
        createAddons: boolOf(json['createAddons']) ?? true,
        createThirdPartyAddons: boolOf(json['createThirdPartyAddons']) ?? true,
        createConfigDir: boolOf(json['createConfigDir']) ?? true,
        dbHost: (json['dbHost'] ?? 'localhost').toString(),
        dbPort: intOf(json['dbPort']) ?? 5432,
        dbUser: (json['dbUser'] ?? 'odoo').toString(),
        dbPassword: (json['dbPassword'] ?? '').toString(),
        dbSslmode: (json['dbSslmode'] ?? 'prefer').toString(),
      );
}
