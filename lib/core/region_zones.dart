/// Birden çok saat dilimi olan **ve** yaz saati uygulayan ülkelerde eyalet →
/// saat dilimi.
///
/// Bu ülkelerde o günkü saat farkı dilimi ayırt etmeye yetmez: Phoenix ile
/// Denver kışın aynı, yazın farklıdır. Şehir listesindeki ad eyaleti taşıyor
/// ("El Paso-Texas"). Eyâletin içinden sınır geçiyorsa koordinata bakılır.
String? regionZone(String country, String region, double lat, double lon) {
  // "Quebec (Anticosti Island)" → "Quebec"; ada adı ayrıca denenir.
  final base = region.split(' (').first.trim();
  final hasPlace = lat != 0 || lon != 0;
  switch (country) {
    case 'Amerika Birleşik Devletleri':
      if (hasPlace) {
        final split = switch (base) {
          'Texas' when lon < -104.9 => 'America/Denver',
          'Florida' when lon < -85.0 && lat > 29.6 => 'America/Chicago',
          'Tennessee' when lon > -85.3 => 'America/New_York',
          'Kentucky' when lon < -86.0 => 'America/Chicago',
          'Indiana' when lon < -87.0 && (lat > 40.9 || lat < 38.5) =>
            'America/Chicago',
          'Michigan' when lon < -87.5 && lat < 46.7 => 'America/Menominee',
          'North Dakota' when lon < -101.5 && lat < 47.5 => 'America/Denver',
          'South Dakota' when lon < -100.6 => 'America/Denver',
          'Nebraska' when lon < -101.0 => 'America/Denver',
          'Kansas' when lon < -101.4 && lat < 40.0 => 'America/Denver',
          'Oregon' when lon > -118.2 && lat < 44.5 => 'America/Boise',
          'Idaho' when lat > 45.5 => 'America/Los_Angeles',
          'Alaska' when lon < -169.5 || lon > 0 => 'America/Adak',
          _ => null,
        };
        if (split != null) return split;
      }
      return _us[base];
    case 'Kanada':
      if (hasPlace) {
        if (base == 'Ontario' && lon < -90) return 'America/Winnipeg';
        if (base == 'Nunavut') {
          if (lon < -102) return 'America/Cambridge_Bay';
          if (lon < -85) return 'America/Rankin_Inlet';
        }
      }
      if (region.contains('Labrador')) return 'America/Goose_Bay';
      return _canada[base.replaceAll('İ', 'i')];
    case 'Avustralya':
      if (base == 'New South Wales' && hasPlace && lon < 142.0) {
        return 'Australia/Broken_Hill';
      }
      return _australia[base];
    case 'Meksika':
      if (hasPlace) {
        final border = switch (base) {
          'Tamaulipas' when lat > 25.8 => 'America/Matamoros',
          'Coahuila' when lat > 28.6 => 'America/Matamoros',
          'Nuevo León' when lat > 27.3 => 'America/Matamoros',
          'Chihuahua' when lat > 31.0 && lon < -105.8 => 'America/Ciudad_Juarez',
          'Chihuahua' when lat > 29.5 && lon > -104.8 => 'America/Ojinaga',
          _ => null,
        };
        if (border != null) return border;
      }
      return _mexico[base] ?? 'America/Mexico_City';
    case 'Şili':
      return switch (base) {
        'Magallanes y Antártica Chilena' => 'America/Punta_Arenas',
        'Aisén' => 'America/Coyhaique',
        'Easter Island' => 'Pacific/Easter',
        _ => 'America/Santiago',
      };
    case 'Ukrayna':
      return base == 'Krym' ? 'Europe/Simferopol' : 'Europe/Kyiv';
    case 'İspanya':
      return hasPlace && lon < -12 ? 'Atlantic/Canary' : 'Europe/Madrid';
    case 'Portekiz':
      if (!hasPlace || lon > -12) return 'Europe/Lisbon';
      return lon < -20 ? 'Atlantic/Azores' : 'Atlantic/Madeira';
    case 'Yeni Zelanda':
      return hasPlace && lon < 0 ? 'Pacific/Chatham' : 'Pacific/Auckland';
    case 'Almanya':
      return 'Europe/Berlin';
  }
  return null;
}

const _us = {
  'New York': 'America/New_York', 'Massachusetts': 'America/New_York',
  'Florida': 'America/New_York', 'Ohio': 'America/New_York',
  'West Virginia': 'America/New_York', 'Vermont': 'America/New_York',
  'New Jersey': 'America/New_York', 'Virginia': 'America/New_York',
  'Pennsylvania': 'America/New_York', 'North Carolina': 'America/New_York',
  'South Carolina': 'America/New_York', 'Georgia': 'America/New_York',
  'New Hampshire': 'America/New_York', 'Connecticut': 'America/New_York',
  'Maryland': 'America/New_York', 'Maine': 'America/New_York',
  'Rhode Island': 'America/New_York', 'Delaware': 'America/New_York',
  'District of Columbia': 'America/New_York',
  'Michigan': 'America/Detroit',
  'Indiana': 'America/Indiana/Indianapolis',
  'Kentucky': 'America/New_York',
  'Tennessee': 'America/Chicago', 'Texas': 'America/Chicago',
  'Wisconsin': 'America/Chicago', 'Illinois': 'America/Chicago',
  'Missouri': 'America/Chicago', 'Iowa': 'America/Chicago',
  'Louisiana': 'America/Chicago', 'Nebraska': 'America/Chicago',
  'Kansas': 'America/Chicago', 'Alabama': 'America/Chicago',
  'North Dakota': 'America/Chicago', 'South Dakota': 'America/Chicago',
  'Arkansas': 'America/Chicago', 'Oklahoma': 'America/Chicago',
  'Minnesota': 'America/Chicago', 'Mississippi': 'America/Chicago',
  'Montana': 'America/Denver', 'New Mexico': 'America/Denver',
  'Wyoming': 'America/Denver', 'Colorado': 'America/Denver',
  'Utah': 'America/Denver', 'Idaho': 'America/Boise',
  'Arizona': 'America/Phoenix',
  'California': 'America/Los_Angeles', 'Washington': 'America/Los_Angeles',
  'Oregon': 'America/Los_Angeles', 'Nevada': 'America/Los_Angeles',
  'Alaska': 'America/Anchorage', 'Hawaii': 'Pacific/Honolulu',
  'Porto Rico': 'America/Puerto_Rico', 'Midway Islands': 'Pacific/Midway',
};

const _canada = {
  'British Columbia': 'America/Vancouver', 'Alberta': 'America/Edmonton',
  'Saskatchewan': 'America/Regina', 'Manitoba': 'America/Winnipeg',
  'Ontario': 'America/Toronto', 'Quebec': 'America/Toronto',
  'New Brunswick': 'America/Moncton', 'Nova Scotia': 'America/Halifax',
  'Cape Breton Island': 'America/Glace_Bay',
  'Prince Edward Island': 'America/Halifax',
  'Newfoundland': 'America/St_Johns', 'Yukon Territory': 'America/Whitehorse',
  'Northwest Territories': 'America/Edmonton', 'Nunavut': 'America/Iqaluit',
};

const _australia = {
  'New South Wales': 'Australia/Sydney',
  'Australian Capital Territory': 'Australia/Sydney',
  'Victoria': 'Australia/Melbourne', 'Queensland': 'Australia/Brisbane',
  'South Australia': 'Australia/Adelaide',
  'Northern Territory': 'Australia/Darwin',
  'Western Australia': 'Australia/Perth', 'Tasmania': 'Australia/Hobart',
  'Lord Howe Island Group': 'Australia/Lord_Howe',
  'Norfolk Island': 'Pacific/Norfolk',
  'Cocos (Keeling) Islands': 'Indian/Cocos', 'Cocos': 'Indian/Cocos',
};

const _mexico = {
  'Baja California': 'America/Tijuana',
  'Baja California Sur': 'America/Mazatlan', 'Sinaloa': 'America/Mazatlan',
  'Nayarit': 'America/Mazatlan', 'Sonora': 'America/Hermosillo',
  'Chihuahua': 'America/Chihuahua', 'Quintana Roo': 'America/Cancun',
  'Tamaulipas': 'America/Monterrey', 'Nuevo León': 'America/Monterrey',
  'Coahuila': 'America/Monterrey', 'Yucatán': 'America/Merida',
  'Campeche': 'America/Merida',
};
