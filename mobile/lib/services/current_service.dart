// lib/services/current_service.dart
// THE ONE LINE that decides where the app's data comes from.
//   Milestone 1 -> MockDataService()  (fake data in memory, now deleted)
//   Milestone 7 -> ApiDataService()   (real ASP.NET Core API + MySQL)
// Not final, so the widget tests (test/) can put a fake service here instead of the real API.

import 'api_data_service.dart';
import 'data_service.dart';

DataService dataService = ApiDataService();
