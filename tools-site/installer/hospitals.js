/* Nearest Hospital button (Andrew 23 Dec 2026).
   Hospital emergency departments around the shop, the areas GIDC installs in.
   Names: hospitals that report emergency department times to Ontario Health
   (ontariohealth.ca, Time Spent In Emergency Departments). Addresses: Ontario
   General Hospital Locations (ontario.ca/page/general-hospital-locations),
   checked against the Ontario Health line directory (thehealthline.ca) where
   it moved (Woodstock: 310 Juliana Dr, open 24 hours, 7 days).
   Only full emergency departments: no urgent care centres (Peel Memorial),
   no small sites with reduced or closed overnight hours. Positions are to
   about 1 km, only used to pick the nearest; directions go to the address.
   Outside this area (more than 60 km from all of them) the button opens a
   map search for an emergency department instead. */
(function(){
'use strict';
var ER = [
  ['Cambridge Memorial Hospital', '700 Coronation Blvd, Cambridge, ON', 43.3790, -80.3260],
  ['Grand River Hospital, Kitchener Waterloo Site', '835 King St W, Kitchener, ON', 43.4560, -80.5110],
  ['St. Mary\u2019s General Hospital', '911 Queen\u2019s Blvd, Kitchener, ON', 43.4385, -80.5040],
  ['Guelph General Hospital', '115 Delhi St, Guelph, ON', 43.5555, -80.2565],
  ['Brantford General Hospital', '200 Terrace Hill St, Brantford, ON', 43.1475, -80.2715],
  ['Hamilton General Hospital', '237 Barton St E, Hamilton, ON', 43.2615, -79.8530],
  ['Juravinski Hospital', '711 Concession St, Hamilton, ON', 43.2400, -79.8580],
  ['St. Joseph\u2019s Healthcare Hamilton, Charlton Campus', '50 Charlton Ave E, Hamilton, ON', 43.2495, -79.8710],
  ['McMaster University Medical Centre', '1200 Main St W, Hamilton, ON', 43.2595, -79.9175],
  ['West Lincoln Memorial Hospital', '169 Main St E, Grimsby, ON', 43.1925, -79.5600],
  ['Joseph Brant Hospital', '1245 Lakeshore Rd, Burlington, ON', 43.3170, -79.8040],
  ['Oakville Trafalgar Memorial Hospital', '3001 Hospital Gate, Oakville, ON', 43.4565, -79.7480],
  ['Milton District Hospital', '725 Bronte St S, Milton, ON', 43.5000, -79.8660],
  ['Georgetown Hospital', '1 Princess Anne Dr, Georgetown, ON', 43.6440, -79.9025],
  ['Credit Valley Hospital', '2200 Eglinton Ave W, Mississauga, ON', 43.5590, -79.7030],
  ['Mississauga Hospital', '100 Queensway W, Mississauga, ON', 43.5735, -79.6085],
  ['Brampton Civic Hospital', '2100 Bovaird Dr E, Brampton, ON', 43.7470, -79.7430],
  ['Headwaters Health Care Centre', '100 Rolling Hills Dr, Orangeville, ON', 43.9015, -80.0870],
  ['Stratford General Hospital', '46 General Hospital Dr, Stratford, ON', 43.3700, -80.9900],
  ['Woodstock Hospital', '310 Juliana Dr, Woodstock, ON', 43.1150, -80.7500],
  ['Etobicoke General Hospital', '101 Humber College Blvd, Toronto, ON', 43.7280, -79.6000],
  ['Humber River Hospital', '1235 Wilson Ave, Toronto, ON', 43.7240, -79.4880],
  ['St. Joseph\u2019s Health Centre Toronto', '30 The Queensway, Toronto, ON', 43.6400, -79.4500]
].map(function(r){ return {name: r[0], addr: r[1], lat: r[2], lon: r[3]}; });
var SHOP = {lat: 43.3975, lon: -80.3110, what: 'the shop'};   // 1177 Franklin Blvd, Cambridge
function km(a, b){
  var r = Math.PI / 180, dl = (b.lat - a.lat) * r, dn = (b.lon - a.lon) * r;
  var h = Math.sin(dl / 2) * Math.sin(dl / 2) + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(dn / 2) * Math.sin(dn / 2);
  return 6371 * 2 * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h));
}
window.GidcER = {
  list: ER, shop: SHOP,
  nearest: function(at){
    var best = null;
    ER.forEach(function(h){ var d = km(at, h); if(!best || d < best.km) best = {h: h, km: d}; });
    return best && best.km <= 60 ? best : null;
  },
  directions: function(h){ return 'https://www.google.com/maps/dir/?api=1&travelmode=driving&destination=' + encodeURIComponent(h.name + ', ' + h.addr); },
  search: function(at){ return 'https://www.google.com/maps/search/' + encodeURIComponent('hospital emergency department') + '/@' + at.lat + ',' + at.lon + ',12z'; }
};
})();
