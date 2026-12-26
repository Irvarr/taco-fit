// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'user_goals.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class UserGoalsAdapter extends TypeAdapter<UserGoals> {
  @override
  final typeId = 1;

  @override
  UserGoals read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    dynamic field0, field1, field2, field3, field4, field5, field6, field7;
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
        default:
          reader.read();
      }
    }
    return UserGoals(
      calories: (field0 as num).toDouble(),
      protein: (field1 as num).toDouble(),
      carbs: (field2 as num).toDouble(),
      fats: (field3 as num).toDouble(),
      goalMode: field4 == null ? UserGoals.modeGrams : field4 as String,
      proteinPct: field5 == null ? 30.0 : (field5 as num).toDouble(),
      carbsPct: field6 == null ? 40.0 : (field6 as num).toDouble(),
      fatsPct: field7 == null ? 30.0 : (field7 as num).toDouble(),
    );
  }

  @override
  void write(BinaryWriter writer, UserGoals obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.calories)
      ..writeByte(1)
      ..write(obj.protein)
      ..writeByte(2)
      ..write(obj.carbs)
      ..writeByte(3)
      ..write(obj.fats)
      ..writeByte(4)
      ..write(obj.goalMode)
      ..writeByte(5)
      ..write(obj.proteinPct)
      ..writeByte(6)
      ..write(obj.carbsPct)
      ..writeByte(7)
      ..write(obj.fatsPct);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserGoalsAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
