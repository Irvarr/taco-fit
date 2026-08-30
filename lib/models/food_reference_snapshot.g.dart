// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'food_reference_snapshot.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class ServingSnapshotAdapter extends TypeAdapter<ServingSnapshot> {
  @override
  final int typeId = 3;

  @override
  ServingSnapshot read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return ServingSnapshot(
      amount: fields[0] as double,
      description: fields[1] as String,
      grams: fields[2] as double?,
      isDefault: fields[3] as bool,
      source: fields[4] as String,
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
  final int typeId = 2;

  @override
  FoodReferenceSnapshot read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return FoodReferenceSnapshot(
      foodId: fields[0] as String,
      source: fields[1] as String,
      name: fields[2] as String,
      brand: fields[3] as String?,
      baseUnit: fields[4] as String,
      kcalPer100: fields[5] as double?,
      proteinPer100: fields[6] as double?,
      carbPer100: fields[7] as double?,
      fatPer100: fields[8] as double?,
      extendedNutrients: (fields[9] as Map?)?.cast<String, double>(),
      servings: (fields[10] as List?)?.cast<ServingSnapshot>(),
      processingLevel: fields[11] as String?,
      catalogVersion: fields[12] as String?,
      capturedAt: fields[13] as DateTime,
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
