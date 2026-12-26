// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'meal_entry.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class MealEntryAdapter extends TypeAdapter<MealEntry> {
  @override
  final typeId = 0;

  @override
  MealEntry read(BinaryReader reader) {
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
        field13,
        field14,
        field15;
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
        case 14:
          field14 = reader.read();
        case 15:
          field15 = reader.read();
        default:
          reader.read();
      }
    }
    return MealEntry(
      id: field0 as String,
      foodId: field1 as String,
      foodName: field2 as String,
      grams: (field3 as num).toDouble(),
      calories: (field4 as num).toDouble(),
      protein: (field5 as num).toDouble(),
      carbs: (field6 as num).toDouble(),
      fats: (field7 as num).toDouble(),
      processingLevel: field8 as String,
      loggedAt: field9 as DateTime,
      category: field10 as String?,
      diaryDateIso: field11 as String?,
      updatedAt: field12 as DateTime?,
      nutrients: (field13 as Map?)?.cast<String, double>(),
      servingQuantity: (field14 as num?)?.toDouble(),
      servingUnit: field15 as String?,
    );
  }

  @override
  void write(BinaryWriter writer, MealEntry obj) {
    writer
      ..writeByte(16)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.foodId)
      ..writeByte(2)
      ..write(obj.foodName)
      ..writeByte(3)
      ..write(obj.grams)
      ..writeByte(4)
      ..write(obj.calories)
      ..writeByte(5)
      ..write(obj.protein)
      ..writeByte(6)
      ..write(obj.carbs)
      ..writeByte(7)
      ..write(obj.fats)
      ..writeByte(8)
      ..write(obj.processingLevel)
      ..writeByte(9)
      ..write(obj.loggedAt)
      ..writeByte(10)
      ..write(obj.category)
      ..writeByte(11)
      ..write(obj.diaryDateIso)
      ..writeByte(12)
      ..write(obj.updatedAt)
      ..writeByte(13)
      ..write(obj.nutrients)
      ..writeByte(14)
      ..write(obj.servingQuantity)
      ..writeByte(15)
      ..write(obj.servingUnit);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MealEntryAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
