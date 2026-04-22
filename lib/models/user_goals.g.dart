// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'user_goals.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class UserGoalsAdapter extends TypeAdapter<UserGoals> {
  @override
  final int typeId = 1;

  @override
  UserGoals read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return UserGoals(
      calories: fields[0] as double,
      protein: fields[1] as double,
      carbs: fields[2] as double,
      fats: fields[3] as double,
      goalMode: fields[4] as String,
      proteinPct: fields[5] as double,
      carbsPct: fields[6] as double,
      fatsPct: fields[7] as double,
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
