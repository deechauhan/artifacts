import SwiftData

/// How to change the schema:
/// 1. Freeze today's models as nested types in a new `SchemaVn.swift` (see `SchemaV1`), unless
///    they're already frozen there.
/// 2. Change the top-level models in `Models.swift` and add `SchemaVn+1` listing them.
/// 3. Append it to `ArtifactsMigrationPlan.schemas` with a `MigrationStage` (lightweight where
///    possible) in `stages`; point `CurrentSchema` at it.
/// 4. Add a test that the older store opens and migrates (see `SchemaMigrationTests`).
///
/// Version 2 (#299): a photo can be a video. `Photo.videoData` and `Photo.videoDuration`.
public enum SchemaV2: VersionedSchema {
    public static var versionIdentifier: Schema.Version {
        Schema.Version(2, 0, 0)
    }

    public static var models: [any PersistentModel.Type] {
        ModelModule.models
    }
}

/// The schema version this build writes.
public typealias CurrentSchema = SchemaV2

/// Every schema version the app has shipped, oldest first, and how to move between them.
public enum ArtifactsMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self]
    }

    public static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)]
    }
}
