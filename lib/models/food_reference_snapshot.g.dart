// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'food_reference_snapshot.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class ServingSnapshotAdapter extends TypeAdapter<ServingSnapshot> {
  @override
  final typeId = 3;

  @override
  ServingSnapshot read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    dynamic field0, field1, field2, field3, field4;
    for (var i = 0; i < numOfFields; i++) {
      switch (reader.readByte()) {
        case 0:
          field0 = reader.read();
        case 1:
          field1 = reader.read();
        case 2:
          field2 = reader.read();
        case 3:
          field3 = reader.read();
        case 4:
          field4 = reader.read();
        default:
          reader.read();
      }
    }
    return ServingSnapshot(
      amount: (field0 as num).toDouble(),
      description: field1 as String,
      grams: (field2 as num?)?.toDouble(),
      isDefault: field3 == null ? false : field3 as bool,
      source: field4 == null ? ServingSource.fdcPortion : field4 as String,
    );
  }

  @override
  void write(BinaryWriter writer, ServingSnapshot obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.amount)
      ..writeByte(1)
      ..write(obj.description)
      ..writeByte(2)
      ..write(obj.grams)
      ..writeByte(3)
      ..write(obj.isDefault)
      ..writeByte(4)
      ..write(obj.source);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ServingSnapshotAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

class FoodReferenceSnapshotAdapter extends TypeAdapter<FoodReferenceSnapshot> {
  @override
  final typeId = 2;

  @override
  FoodReferenceSnapshot read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    dynamic field0,
        field1,
        field2,
        field3,
        field4,
        field5,
        field6,
        field7,
        field8,
        field9,
        field10,
        field11,
        field12,
        field13;
    for (var i = 0; i < numOfFields; i++) {
      switch (reader.readByte()) {
        case 0:
          field0 = reader.read();
        case 1:
          field1 = reader.read();
        case 2:
          field2 = reader.read();
        case 3:
          field3 = reader.read();
        case 4:
          field4 = reader.read();
        case 5:
          field5 = reader.read();
        case 6:
          field6 = reader.read();
        case 7:
          field7 = reader.read();
        case 8:
          field8 = reader.read();
        case 9:
          field9 = reader.read();
        case 10:
          field10 = reader.read();
        case 11:
          field11 = reader.read();
        case 12:
          field12 = reader.read();
        case 13:
          field13 = reader.read();
        default:
          reader.read();
      }
    }
    return FoodReferenceSnapshot(
      foodId: field0 as String,
      source: field1 as String,
      name: field2 as String,
      brand: field3 as String?,
      baseUnit: field4 == null ? 'g' : field4 as String,
      kcalPer100: (field5 as num?)?.toDouble(),
      proteinPer100: (field6 as num?)?.toDouble(),
      carbPer100: (field7 as num?)?.toDouble(),
      fatPer100: (field8 as num?)?.toDouble(),
      extendedNutrients: (field9 as Map?)?.cast<String, double>(),
      servings: (field10 as List?)?.cast<ServingSnapshot>(),
      processingLevel: field11 as String?,
      catalogVersion: field12 as String?,
      capturedAt: field13 as DateTime,
    );
  }

  @override
  void write(BinaryWriter writer, FoodReferenceSnapshot obj) {
    writer
      ..writeByte(14)
      ..writeByte(0)
      ..write(obj.foodId)
      ..writeByte(1)
      ..write(obj.source)
      ..writeByte(2)
      ..write(obj.name)
      ..writeByte(3)
      ..write(obj.brand)
      ..writeByte(4)
      ..write(obj.baseUnit)
      ..writeByte(5)
      ..write(obj.kcalPer100)
      ..writeByte(6)
      ..write(obj.proteinPer100)
      ..writeByte(7)
      ..write(obj.carbPer100)
      ..writeByte(8)
      ..write(obj.fatPer100)
      ..writeByte(9)
      ..write(obj.extendedNutrients)
      ..writeByte(10)
      ..write(obj.servings)
      ..writeByte(11)
      ..write(obj.processingLevel)
      ..writeByte(12)
      ..write(obj.catalogVersion)
      ..writeByte(13)
      ..write(obj.capturedAt);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FoodReferenceSnapshotAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
