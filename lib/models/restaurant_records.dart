import 'package:flutter/widgets.dart';

const restaurantDishReviewLimit = 100;

class RestaurantDish {
  RestaurantDish({required this.id, required this.name, this.review = ''}) {
    if (id.isEmpty ||
        name.trim().isEmpty ||
        review.characters.length > restaurantDishReviewLimit) {
      throw const FormatException('Invalid restaurant dish');
    }
  }

  final String id;
  final String name;
  final String review;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'review': review};

  factory RestaurantDish.fromJson(Map<String, dynamic> json) => RestaurantDish(
    id: json['id'] as String,
    name: json['name'] as String,
    review: json['review'] as String? ?? '',
  );
}

class RestaurantRecord {
  RestaurantRecord({
    required this.id,
    required this.name,
    required this.location,
    this.review = '',
    List<RestaurantDish> dishes = const [],
  }) : dishes = List.unmodifiable(dishes) {
    if (id.isEmpty ||
        name.trim().isEmpty ||
        location.trim().isEmpty ||
        dishes.map((dish) => dish.id).toSet().length != dishes.length) {
      throw const FormatException('Invalid restaurant record');
    }
  }

  final String id;
  final String name;
  final String location;
  final String review;
  final List<RestaurantDish> dishes;

  RestaurantRecord withDishes(List<RestaurantDish> value) => RestaurantRecord(
    id: id,
    name: name,
    location: location,
    review: review,
    dishes: value,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'location': location,
    'review': review,
    'dishes': dishes.map((dish) => dish.toJson()).toList(),
  };

  factory RestaurantRecord.fromJson(Map<String, dynamic> json) =>
      RestaurantRecord(
        id: json['id'] as String,
        name: json['name'] as String,
        location: json['location'] as String,
        review: json['review'] as String? ?? '',
        dishes: (json['dishes'] as List)
            .map(
              (dish) =>
                  RestaurantDish.fromJson(Map<String, dynamic>.from(dish)),
            )
            .toList(),
      );
}

class RestaurantList {
  RestaurantList({
    required this.id,
    required this.name,
    List<RestaurantRecord> restaurants = const [],
  }) : restaurants = List.unmodifiable(restaurants) {
    if (id.isEmpty ||
        name.trim().isEmpty ||
        restaurants.map((record) => record.id).toSet().length !=
            restaurants.length) {
      throw const FormatException('Invalid restaurant list');
    }
  }

  final String id;
  final String name;
  final List<RestaurantRecord> restaurants;

  RestaurantList withRestaurants(List<RestaurantRecord> value) =>
      RestaurantList(id: id, name: name, restaurants: value);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'restaurants': restaurants.map((record) => record.toJson()).toList(),
  };

  factory RestaurantList.fromJson(Map<String, dynamic> json) => RestaurantList(
    id: json['id'] as String,
    name: json['name'] as String,
    restaurants: (json['restaurants'] as List)
        .map(
          (record) =>
              RestaurantRecord.fromJson(Map<String, dynamic>.from(record)),
        )
        .toList(),
  );
}

class RestaurantData {
  RestaurantData({required List<RestaurantList> lists, String? selectedId})
    : lists = List.unmodifiable(lists),
      selectedId = lists.any((list) => list.id == selectedId)
          ? selectedId!
          : lists.firstOrNull?.id ?? '' {
    if (lists.isEmpty ||
        lists.map((list) => list.id).toSet().length != lists.length) {
      throw const FormatException('Invalid restaurant lists');
    }
  }

  factory RestaurantData.empty() => RestaurantData(
    lists: [RestaurantList(id: 'default', name: '默认名单')],
  );

  final List<RestaurantList> lists;
  final String selectedId;

  RestaurantList get selected =>
      lists.firstWhere((list) => list.id == selectedId);

  RestaurantData replace(RestaurantList list) => RestaurantData(
    lists: lists
        .map((current) => current.id == list.id ? list : current)
        .toList(),
    selectedId: selectedId,
  );

  Map<String, dynamic> toJson() => {
    'lists': lists.map((list) => list.toJson()).toList(),
    'selectedId': selectedId,
  };

  factory RestaurantData.fromJson(Map<String, dynamic> json) => RestaurantData(
    lists: (json['lists'] as List)
        .map((list) => RestaurantList.fromJson(Map<String, dynamic>.from(list)))
        .toList(),
    selectedId: json['selectedId'] as String?,
  );
}
