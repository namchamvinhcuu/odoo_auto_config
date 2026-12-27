import 'json_values.dart';

class ProjectInfo {
  final String name;
  final String path;
  final String description;
  final int httpPort;
  final int longpollingPort;
  final String createdAt;
  final bool favourite;
  final String? nginxSubdomain;
  final String? dbName;

  const ProjectInfo({
    required this.name,
    required this.path,
    required this.description,
    required this.httpPort,
    required this.longpollingPort,
    required this.createdAt,
    this.favourite = false,
    this.nginxSubdomain,
    this.dbName,
  });

  bool get hasNginx => nginxSubdomain != null && nginxSubdomain!.isNotEmpty;
  bool get hasDb => dbName != null && dbName!.isNotEmpty;

  ProjectInfo copyWith({
    int? httpPort,
    int? longpollingPort,
    bool? favourite,
    String? Function()? nginxSubdomain,
    String? Function()? dbName,
  }) =>
      ProjectInfo(
        name: name,
        path: path,
        description: description,
        httpPort: httpPort ?? this.httpPort,
        longpollingPort: longpollingPort ?? this.longpollingPort,
        createdAt: createdAt,
        favourite: favourite ?? this.favourite,
        nginxSubdomain: nginxSubdomain != null
            ? nginxSubdomain()
            : this.nginxSubdomain,
        dbName: dbName != null ? dbName() : this.dbName,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'path': path,
        'description': description,
        'httpPort': httpPort,
        'longpollingPort': longpollingPort,
        'createdAt': createdAt,
        'favourite': favourite,
        'nginxSubdomain': nginxSubdomain,
        'dbName': dbName,
      };

  factory ProjectInfo.fromJson(Map<String, dynamic> json) => ProjectInfo(
        name: (json['name'] ?? '').toString(),
        path: (json['path'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
        httpPort: intOf(json['httpPort']) ?? 8069,
        longpollingPort: intOf(json['longpollingPort']) ?? 8072,
        createdAt: (json['createdAt'] ?? '').toString(),
        favourite: boolOf(json['favourite']) ?? false,
        nginxSubdomain: json['nginxSubdomain']?.toString(),
        dbName: json['dbName']?.toString(),
      );
}
