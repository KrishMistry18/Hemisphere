import 'package:latlong2/latlong.dart';

import '../models/community_event.dart';
import '../models/map_marker.dart';
import '../models/resource_listing.dart';

/// Isolated, explicitly fictional sample data used solely when
/// [DemoModeProvider.instance.isDemoMode] is true.
///
/// Contains zero real user records, emails, phone numbers, or production IDs.
class DemoData {
  DemoData._();

  static const String neighborhoodLabel = 'Demo Harbor (Sample Data)';
  static const LatLng center = LatLng(19.0760, 72.8777);

  static const Map<String, dynamic> profile = {
    'id': 'demo-user',
    'displayName': 'Alex Rivera (Demo)',
    'bio': 'Fictional portfolio demo profile. No real account or personal data is used.',
    'followers': ['demo-neighbor-1', 'demo-neighbor-2'],
    'following': ['demo-neighbor-1'],
  };

  static final List<MapMarkerData> markers = [
    MapMarkerData(
      id: 'demo-marker-1',
      title: '[DEMO] Road Construction',
      description: 'Simulated lane closure for demonstration only. No external authorities notified.',
      position: const LatLng(19.0792, 72.8794),
      type: MarkerType.roadConstruction,
      timestamp: DateTime.now().subtract(const Duration(hours: 2)),
      reportedBy: 'Priya S. (Demo)',
      neighborhoodId: 'demo',
      createdBy: 'demo-neighbor-1',
    ),
    MapMarkerData(
      id: 'demo-marker-2',
      title: '[DEMO] Waste Bin Overflow',
      description: 'Simulated waste report marker shown in Demo Mode only.',
      position: const LatLng(19.0734, 72.8748),
      type: MarkerType.wasteCollection,
      timestamp: DateTime.now().subtract(const Duration(hours: 5)),
      reportedBy: 'Rohan K. (Demo)',
      neighborhoodId: 'demo',
      createdBy: 'demo-neighbor-2',
    ),
    MapMarkerData(
      id: 'demo-marker-3',
      title: '[DEMO] Weekend Cleanup Meetup',
      description: 'Simulated community event pin for portfolio exploration.',
      position: const LatLng(19.0771, 72.8712),
      type: MarkerType.communityEvent,
      timestamp: DateTime.now().subtract(const Duration(days: 1)),
      reportedBy: 'Alex Rivera (Demo)',
      neighborhoodId: 'demo',
      createdBy: 'demo-user',
    ),
    MapMarkerData(
      id: 'demo-marker-4',
      title: '[DEMO] Shared Tool Library',
      description: 'Fictional neighborhood lending resource.',
      position: const LatLng(19.0748, 72.8820),
      type: MarkerType.sharedResource,
      timestamp: DateTime.now().subtract(const Duration(hours: 18)),
      reportedBy: 'Maya D. (Demo)',
      neighborhoodId: 'demo',
      createdBy: 'demo-neighbor-3',
    ),
  ];

  static final List<CommunityEvent> events = [
    CommunityEvent(
      id: 'demo-event-1',
      title: '[DEMO] Saturday Park Cleanup',
      description: 'Fictional sample event demonstrating community meetup cards and RSVP controls.',
      organizer: 'Priya S. (Demo)',
      dateTime: DateTime.now().add(const Duration(days: 3)),
      location: 'Central Promenade (Demo)',
      category: 'Environment',
      attendees: 14,
      maxAttendees: 30,
      neighborhoodId: 'demo',
      createdBy: 'demo-neighbor-1',
      joinedBy: const ['demo-neighbor-2'],
    ),
    CommunityEvent(
      id: 'demo-event-2',
      title: '[DEMO] Evening Neighborhood Walk',
      description: 'Fictional group walking meetup for exploring the events feed.',
      organizer: 'Rohan K. (Demo)',
      dateTime: DateTime.now().add(const Duration(days: 5)),
      location: 'Harbor Loop Gate (Demo)',
      category: 'Safety',
      attendees: 9,
      maxAttendees: 20,
      neighborhoodId: 'demo',
      createdBy: 'demo-neighbor-2',
      joinedBy: const ['demo-user'],
    ),
  ];

  static final List<ResourceListing> resources = [
    ResourceListing(
      id: 'demo-resource-1',
      title: '[DEMO] Cordless Drill Kit',
      description: 'Sample shared tool listing. Messaging is simulated in Demo Mode.',
      ownerName: 'Maya D. (Demo)',
      ownerAvatar: 'M',
      category: ResourceCategory.tools,
      isAvailable: true,
      postedAt: DateTime.now().subtract(const Duration(hours: 6)),
      neighborhoodId: 'demo',
      createdBy: 'demo-neighbor-3',
    ),
    ResourceListing(
      id: 'demo-resource-2',
      title: '[DEMO] Folding Ladder (6 ft)',
      description: 'Sample household item listing for exploring the Resource Hub.',
      ownerName: 'Rohan K. (Demo)',
      ownerAvatar: 'R',
      category: ResourceCategory.other,
      isAvailable: true,
      postedAt: DateTime.now().subtract(const Duration(days: 2)),
      neighborhoodId: 'demo',
      createdBy: 'demo-neighbor-2',
    ),
  ];

  static final List<ResourceListing> hobbies = [
    ResourceListing(
      id: 'demo-hobby-1',
      title: '[DEMO] Morning Cycling Circle',
      description: 'Fictional local cycling group for Demo Mode.',
      ownerName: 'Priya S. (Demo)',
      ownerAvatar: 'P',
      category: ResourceCategory.sports,
      isAvailable: true,
      postedAt: DateTime.now().subtract(const Duration(hours: 10)),
      neighborhoodId: 'demo',
      createdBy: 'demo-neighbor-1',
    ),
  ];

  static const List<Map<String, dynamic>> chats = [
    {
      'id': 'demo-chat-1',
      'otherName': 'Priya S. (Demo)',
      'lastMessage': 'See you at the simulated Saturday cleanup!',
      'timestampLabel': 'Demo',
    },
    {
      'id': 'demo-chat-2',
      'otherName': 'Maya D. (Demo)',
      'lastMessage': 'Happy to demonstrate shared tool borrowing.',
      'timestampLabel': 'Demo',
    },
  ];

  static const Map<String, List<Map<String, String>>> chatMessages = {
    'demo-chat-1': [
      {'sender': 'Priya S. (Demo)', 'text': 'Welcome to the Hemisphere Demo inbox!'},
      {'sender': 'You', 'text': 'This thread uses fictional local data only.'},
      {'sender': 'Priya S. (Demo)', 'text': 'See you at the simulated Saturday cleanup!'},
    ],
    'demo-chat-2': [
      {'sender': 'Maya D. (Demo)', 'text': 'Happy to demonstrate shared tool borrowing.'},
    ],
  };

  static final List<Map<String, dynamic>> sampleEmissions = [
    {
      'vehicleModel': 'Sample Compact Hatchback',
      'vehicleYear': '2020',
      'totalEmissionGrams': 2100.0,
      'method': 'Emission-Factor Estimate (Demo)',
      'distanceKm': 15.0,
    },
    {
      'vehicleModel': 'Sample Electric Scooter',
      'vehicleYear': '2023',
      'totalEmissionGrams': 0.0,
      'method': 'Tailpipe Factor Estimate (Demo)',
      'distanceKm': 12.0,
    },
  ];
}
