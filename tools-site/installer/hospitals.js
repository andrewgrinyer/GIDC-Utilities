/* Nearest Hospital button (Andrew 23 Dec 2026).
   Every full hospital emergency department in Southern Ontario from Windsor
   to Brockville and up to Huntsville and Parry Sound. Names: the hospital
   sites that report emergency department times to Ontario Health
   (ontariohealth.ca, Time Spent In Emergency Departments). Addresses: Ontario
   General Hospital Locations (ontario.ca/page/general-hospital-locations),
   checked against the Ontario Health line (thehealthline.ca) where a site
   moved (Woodstock: 310 Juliana Dr, open 24 hours, 7 days). London
   University Hospital is at 339 Windermere Rd.
   Left out: urgent care centres that are on the Ontario Health list (Peel
   Memorial, Queensway, Fort Erie, Port Colborne, Hotel Dieu Kingston,
   St. Joseph's London), CAMH and the children's hospitals.
   Flagged 1 = small sites that have closed overnight at times: never the
   first choice; shown as a second choice, "Call Ahead, May Close Overnight",
   when one is closer than the first choice.
   Positions are to about 1 km, used only to pick the closest three; the app
   then asks Google for the quickest drive to each (straight line when it
   cannot). Directions go to the name and address. More than 60 km from every
   site: a map search for an emergency department instead. */
(function(){
'use strict';
var ER = [
  ['Cambridge Memorial Hospital', '700 Coronation Blvd, Cambridge, ON', 43.3790, -80.3260],
  ['Grand River Hospital, Kitchener Waterloo Site', '835 King St W, Kitchener, ON', 43.4560, -80.5110],
  ['St. Mary\u2019s General Hospital', '911 Queen\u2019s Blvd, Kitchener, ON', 43.4385, -80.5040],
  ['Guelph General Hospital', '115 Delhi St, Guelph, ON', 43.5555, -80.2565],
  ['Groves Memorial Community Hospital', '131 Frederick Campbell St, Fergus, ON', 43.7120, -80.3640],
  ['Palmerston and District Hospital', '500 Whites Rd, Palmerston, ON', 43.8300, -80.8460, 1],
  ['Louise Marshall Hospital', '630 Dublin St, Mount Forest, ON', 43.9740, -80.7300, 1],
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
  ['Etobicoke General Hospital', '101 Humber College Blvd, Toronto, ON', 43.7285, -79.6015],
  ['Headwaters Health Care Centre', '100 Rolling Hills Dr, Orangeville, ON', 43.9015, -80.0870],
  ['Stevenson Memorial Hospital', '200 Fletcher Cres, Alliston, ON', 44.1475, -79.8565],
  ['Toronto General Hospital', '200 Elizabeth St, Toronto, ON', 43.6590, -79.3880],
  ['Toronto Western Hospital', '399 Bathurst St, Toronto, ON', 43.6535, -79.4055],
  ['Mount Sinai Hospital', '600 University Ave, Toronto, ON', 43.6575, -79.3905],
  ['St. Michael\u2019s Hospital', '30 Bond St, Toronto, ON', 43.6535, -79.3780],
  ['St. Joseph\u2019s Health Centre Toronto', '30 The Queensway, Toronto, ON', 43.6400, -79.4500],
  ['Michael Garron Hospital', '825 Coxwell Ave, Toronto, ON', 43.6905, -79.3255],
  ['Sunnybrook Health Sciences Centre', '2075 Bayview Ave, Toronto, ON', 43.7225, -79.3760],
  ['North York General Hospital', '4001 Leslie St, Toronto, ON', 43.7690, -79.3625],
  ['Humber River Hospital', '1235 Wilson Ave, Toronto, ON', 43.7240, -79.4880],
  ['Scarborough General Hospital', '3050 Lawrence Ave E, Toronto, ON', 43.7555, -79.2460],
  ['Scarborough Birchmount Hospital', '3030 Birchmount Rd, Toronto, ON', 43.8015, -79.3065],
  ['Scarborough Centenary Hospital', '2867 Ellesmere Rd, Toronto, ON', 43.7795, -79.2045],
  ['Cortellucci Vaughan Hospital', '3200 Major Mackenzie Dr W, Vaughan, ON', 43.8640, -79.5470],
  ['Mackenzie Richmond Hill Hospital', '10 Trench St, Richmond Hill, ON', 43.8790, -79.4395],
  ['Markham Stouffville Hospital', '381 Church St, Markham, ON', 43.8825, -79.2340],
  ['Southlake Health, Newmarket', '596 Davis Dr, Newmarket, ON', 44.0525, -79.4520],
  ['Uxbridge Hospital', '4 Campbell Dr, Uxbridge, ON', 44.1055, -79.1290, 1],
  ['Ajax Pickering Hospital', '580 Harwood Ave S, Ajax, ON', 43.8380, -79.0185],
  ['Oshawa Hospital', '1 Hospital Ct, Oshawa, ON', 43.9050, -78.8640],
  ['Bowmanville Hospital', '47 Liberty St S, Bowmanville, ON', 43.9095, -78.6815],
  ['Port Perry Hospital', '451 Paxton St, Port Perry, ON', 44.1015, -78.9590, 1],
  ['Royal Victoria Regional Health Centre', '201 Georgian Dr, Barrie, ON', 44.4155, -79.6645],
  ['Collingwood General and Marine Hospital', '459 Hume St, Collingwood, ON', 44.4925, -80.2265],
  ['Georgian Bay General Hospital', '1112 St. Andrew\u2019s Dr, Midland, ON', 44.7400, -79.9010],
  ['Orillia Soldiers\u2019 Memorial Hospital', '170 Colborne St W, Orillia, ON', 44.6120, -79.4245],
  ['South Muskoka Memorial Hospital', '75 Ann St, Bracebridge, ON', 45.0430, -79.3050],
  ['Huntsville District Memorial Hospital', '100 Frank Miller Dr, Huntsville, ON', 45.3260, -79.2240],
  ['West Parry Sound Health Centre', '6 Albert St, Parry Sound, ON', 45.3445, -80.0400],
  ['Haliburton Hospital', '7199 Gelert Rd, Haliburton, ON', 45.0490, -78.5090, 1],
  ['Ross Memorial Hospital', '10 Angeline St N, Lindsay, ON', 44.3555, -78.7605],
  ['Peterborough Regional Health Centre', '1 Hospital Dr, Peterborough, ON', 44.2970, -78.3490],
  ['Northumberland Hills Hospital', '1000 DePalma Dr, Cobourg, ON', 43.9760, -78.1910],
  ['Campbellford Memorial Hospital', '146 Oliver Rd, Campbellford, ON', 44.3110, -77.7930],
  ['Belleville General Hospital', '265 Dundas St E, Belleville, ON', 44.1650, -77.3685],
  ['Trenton Memorial Hospital', '242 King St, Trenton, ON', 44.1050, -77.5800],
  ['Prince Edward County Memorial Hospital', '403 Main St E, Picton, ON', 44.0040, -77.1300],
  ['North Hastings Hospital', '1H Manor Lane, Bancroft, ON', 45.0570, -77.8500, 1],
  ['Lennox and Addington County General Hospital', '8 Richmond Park Dr, Napanee, ON', 44.2560, -76.9700],
  ['Kingston General Hospital', '76 Stuart St, Kingston, ON', 44.2245, -76.4935],
  ['Brockville General Hospital', '75 Charles St, Brockville, ON', 44.5895, -75.6870],
  ['Marotta Family Hospital', '1200 Fourth Ave, St. Catharines, ON', 43.1530, -79.2810],
  ['Greater Niagara General Hospital', '5546 Portage Rd, Niagara Falls, ON', 43.0960, -79.0955],
  ['Welland Hospital', '65 Third St, Welland, ON', 42.9900, -79.2460],
  ['Haldimand War Memorial Hospital', '206 John St, Dunnville, ON', 42.9055, -79.6215],
  ['West Haldimand General Hospital', '75 Parkview Rd, Hagersville, ON', 42.9640, -80.0525],
  ['Norfolk General Hospital', '365 West St, Simcoe, ON', 42.8455, -80.3105],
  ['Tillsonburg District Memorial Hospital', '167 Rolph St, Tillsonburg, ON', 42.8590, -80.7300],
  ['Woodstock Hospital', '310 Juliana Dr, Woodstock, ON', 43.1150, -80.7500],
  ['Alexandra Hospital', '29 Noxon St, Ingersoll, ON', 43.0400, -80.8790],
  ['Stratford General Hospital', '46 General Hospital Dr, Stratford, ON', 43.3700, -80.9900],
  ['St. Marys Memorial Hospital', '267 Queen St W, St. Marys, ON', 43.2580, -81.1500, 1],
  ['Listowel Memorial Hospital', '255 Elizabeth St E, Listowel, ON', 43.7340, -80.9440],
  ['Wingham and District Hospital', '270 Carling Terrace, Wingham, ON', 43.8880, -81.3160, 1],
  ['Seaforth Community Hospital', '24 Centennial Dr, Seaforth, ON', 43.5530, -81.3870, 1],
  ['Clinton Public Hospital', '98 Shipley St, Clinton, ON', 43.6170, -81.5330, 1],
  ['Alexandra Marine and General Hospital', '120 Napier St, Goderich, ON', 43.7430, -81.7140],
  ['South Huron Hospital', '24 Huron St W, Exeter, ON', 43.3480, -81.4850],
  ['University Hospital, London', '339 Windermere Rd, London, ON', 43.0130, -81.2740],
  ['Victoria Hospital, London', '800 Commissioners Rd E, London, ON', 42.9605, -81.2260],
  ['St. Thomas Elgin General Hospital', '189 Elm St, St. Thomas, ON', 42.7710, -81.1800],
  ['Strathroy Middlesex General Hospital', '395 Carrie St, Strathroy, ON', 42.9500, -81.6280],
  ['Four Counties Health Services', '1824 Concession Dr, Newbury, ON', 42.6870, -81.8030, 1],
  ['Bluewater Health, Sarnia', '89 Norman St, Sarnia, ON', 42.9650, -82.3880],
  ['Charlotte Eleanor Englehart Hospital', '450 Blanche St, Petrolia, ON', 42.8790, -82.1460],
  ['Chatham Kent Health Alliance, Chatham', '80 Grand Ave W, Chatham, ON', 42.4060, -82.1900],
  ['Chatham Kent Health Alliance, Wallaceburg', '25 Margaret Ave, Wallaceburg, ON', 42.5940, -82.3910, 1],
  ['Erie Shores HealthCare', '194 Talbot St W, Leamington, ON', 42.0490, -82.6100],
  ['Windsor Regional Hospital, Ouellette Campus', '1030 Ouellette Ave, Windsor, ON', 42.3080, -83.0310],
  ['Windsor Regional Hospital, Metropolitan Campus', '1995 Lens Ave, Windsor, ON', 42.2995, -82.9840],
  ['Kincardine Hospital', '1199 Queen St, Kincardine, ON', 44.1860, -81.6300],
  ['Walkerton Hospital', '21 McGivern St W, Walkerton, ON', 44.1300, -81.1530],
  ['Hanover and District Hospital', '90 7th Ave, Hanover, ON', 44.1530, -81.0270],
  ['Durham Hospital', '320 College St N, Durham, ON', 44.1800, -80.8170, 1],
  ['Chesley Hospital', '39 2nd St SE, Chesley, ON', 44.3020, -81.0940, 1],
  ['Owen Sound Regional Hospital', '1800 8th St E, Owen Sound, ON', 44.5640, -80.9180],
  ['Markdale Hospital', '220 Toronto St S, Markdale, ON', 44.3150, -80.6500],
  ['Meaford Hospital', '229 Nelson St W, Meaford, ON', 44.6050, -80.5960],
  ['Wiarton Hospital', '369 Mary St, Wiarton, ON', 44.7400, -81.1430, 1],
  ['Saugeen Shores Hospital', '340 High St, Southampton, ON', 44.4930, -81.3700, 1],
  ['Lion\u2019s Head Hospital', '22 Moore St, Lion\u2019s Head, ON', 44.9880, -81.2550, 1]
].map(function(r){ return {name: r[0], addr: r[1], lat: r[2], lon: r[3], callAhead: !!r[4]}; });
var SHOP = {lat: 43.3975, lon: -80.3110, what: 'the shop'};   // 1177 Franklin Blvd, Cambridge
function km(a, b){
  var r = Math.PI / 180, dl = (b.lat - a.lat) * r, dn = (b.lon - a.lon) * r;
  var h = Math.sin(dl / 2) * Math.sin(dl / 2) + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(dn / 2) * Math.sin(dn / 2);
  return 6371 * 2 * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h));
}
window.GidcER = {
  list: ER, shop: SHOP,
  /* the closest three full sites by straight line, and the closest call
     ahead site if it is closer than the closest full one */
  near: function(at){
    var all = ER.map(function(h){ return {h: h, km: km(at, h)}; }).sort(function(a, b){ return a.km - b.km; });
    var full = all.filter(function(x){ return !x.h.callAhead; }).slice(0, 3);
    if(!full.length || full[0].km > 60) return null;
    var ca = all.filter(function(x){ return x.h.callAhead; })[0];
    return {full: full, callAhead: ca && ca.km < full[0].km ? ca : null};
  },
  nearest: function(at){ var n = this.near(at); return n ? n.full[0] : null; },
  directions: function(h){ return 'https://www.google.com/maps/dir/?api=1&travelmode=driving&destination=' + encodeURIComponent(h.name + ', ' + h.addr); },
  search: function(at){ return 'https://www.google.com/maps/search/' + encodeURIComponent('hospital emergency department') + '/@' + at.lat + ',' + at.lon + ',12z'; }
};
})();
