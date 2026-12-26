/* Ontario O. Reg. 199/07, Schedule 1: Daily Inspection Of Trucks, Tractors
   And Trailers (Highway Traffic Act). Andrew 23 Dec 2026: "When the Ford
   calendar is on an installer schedule a full Ontario commercial safety
   needs to be completed and a copy of the schedule needs to be included."
   "Schedule 1 is what I meant. A list of defects major and minor."

   The 23 parts are as the regulation names them (checked against the
   current e-Laws text, last amended by O. Reg. 118/24). The defects are the
   schedule's Column 2 (minor) and Column 3 (major), shortened where long;
   the full wording is at https://www.ontario.ca/laws/regulation/070199.
   An inspection is valid for 24 hours (s. 6(3)). The report (s. 7) needs
   the plate, the operator, date and time, location, the inspector's printed
   name, the odometer, the defects found or none, and a signed statement.
   na: parts that may not be on the vehicle, so Not Applicable is offered. */
(function(root){
  'use strict';
  var PARTS = [
    {n: 1, t: 'Air Brake System', na: 1, minor: ['Audible air leak', 'Slow air pressure build up rate'],
      major: ['Pushrod stroke of any brake exceeds the adjustment limit', 'Air loss rate exceeds prescribed limit', 'Inoperative towing vehicle (tractor) protection system', 'Low air warning system fails or system is activated', 'Inoperative service, parking or emergency brake']},
    {n: 2, t: 'Cab', minor: ['Occupant compartment door fails to open'], major: ['Any door fails to close securely']},
    {n: 3, t: 'Cargo Securement', minor: ['Insecure or improper load covering'],
      major: ['Insecure cargo', 'Absence, failure, malfunction or deterioration of required cargo securement device or load covering']},
    {n: 4, t: 'Coupling Devices', na: 1, minor: ['Coupler or mounting has loose or missing fastener'],
      major: ['Coupler is insecure or movement exceeds prescribed limit', 'Coupling or locking mechanism is damaged or fails to lock', 'Defective, incorrect or missing safety chain or cable']},
    {n: 5, t: 'Dangerous Goods', na: 1, minor: [], major: ['Dangerous goods requirements not met']},
    {n: 6, t: 'Driver Controls', minor: ['Accelerator pedal, clutch, gauges, audible and visual indicators or instruments fail to function properly'], major: []},
    {n: 7, t: 'Driver Seat', minor: ['Seat is damaged or fails to remain in set position'], major: ['Seatbelt or tether belt is insecure, missing or malfunctions']},
    {n: 8, t: 'Electric Brake System', na: 1, minor: ['Loose or insecure wiring or electrical connection'], major: ['Inoperative breakaway device', 'Inoperative brake']},
    {n: 9, t: 'Emergency Equipment And Safety Devices', minor: ['Emergency equipment is missing, damaged or defective'], major: []},
    {n: 10, t: 'Exhaust System', minor: ['Exhaust leak'], major: ['Leak that causes exhaust gas to enter the occupant compartment']},
    {n: 11, t: 'Frame And Cargo Body', minor: ['Damaged frame or cargo body'], major: ['Visibly shifted, cracked, collapsing or sagging frame member']},
    {n: 12, t: 'Fuel System', minor: ['Missing fuel tank cap'], major: ['Insecure fuel tank', 'Dripping fuel leak']},
    {n: 13, t: 'General', minor: [], major: ['Serious damage or deterioration that is noticeable and may affect the vehicle\u2019s safe operation']},
    {n: 14, t: 'Glass And Mirrors', minor: ['Required mirror or window glass fails to provide the required view to the driver as a result of being cracked, broken, damaged, missing or maladjusted'],
      major: ['Required mirror or glass has broken or damaged attachments onto vehicle body']},
    {n: 15, t: 'Heater / Defroster', minor: ['Control or system failure'], major: ['Defroster fails to provide unobstructed view through the windshield']},
    {n: 16, t: 'Horn', minor: ['Vehicle has no operative horn'], major: []},
    {n: 17, t: 'Hydraulic Brake System', minor: ['Brake fluid level is below indicated minimum level', 'Parking brake is inoperative'],
      major: ['Brake boost or power assist is not operative', 'Brake fluid leak', 'Brake pedal fade or insufficient brake pedal reserve', 'Activated (other than ABS) warning device', 'Brake fluid reservoir is less than 1/4 full']},
    {n: 18, t: 'Lamps And Reflectors', minor: ['Required lamp does not function as intended', 'Required reflector is missing or partially missing'],
      major: ['When use of lamps is required: failure of both low beam headlamps, or failure of both rearmost tail lamps', 'At all times: failure of a rearmost turn signal lamp, or failure of both rearmost brake lamps']},
    {n: 19, t: 'Steering', minor: ['Steering wheel lash (free play) is greater than normal'], major: ['Steering wheel is insecure, or does not respond normally', 'Steering wheel lash (free play) exceeds prescribed limit']},
    {n: 20, t: 'Suspension System', minor: ['Air leak in air suspension system', 'A broken spring leaf', 'Suspension fastener is loose, missing or broken'],
      major: ['Damaged (patched, cut, bruised, cracked to braid or deflated) air bag or insecure air bag mounting', 'Cracked or broken main spring leaf or more than one broken spring leaf', 'Part of spring leaf or suspension is missing, shifted out of place or in contact with another vehicle component', 'Loose U bolt']},
    {n: 21, t: 'Tires', minor: ['Damaged tread or sidewall of tire', 'Tire leaking, if leak cannot be heard'],
      major: ['Flat tire', 'Tire leaking, if leak can be felt or heard', 'Tread depth is less than wear limit', 'Tire is in contact with another tire or any vehicle component other than mud flap', 'Tire is marked \u201cNot for highway use\u201d', 'Tire has exposed cords in the tread or outer side wall area']},
    {n: 22, t: 'Wheels, Hubs And Fasteners', minor: ['Hub oil below minimum level (when fitted with sight glass)', 'Leaking wheel seal'],
      major: ['Wheel has loose, missing or ineffective fastener', 'Damaged, cracked or broken wheel, rim or attaching part', 'Evidence of imminent wheel, hub or bearing failure']},
    {n: 23, t: 'Windshield Wiper / Washer', minor: ['Control or system malfunction', 'Wiper blade damaged, missing or fails to adequately clear driver\u2019s field of vision'],
      major: ['When use of wipers or washer is required: wiper or washer fails to adequately clear driver\u2019s field of vision in area swept by driver\u2019s side wiper']}
  ];
  root.GidcSchedule1 = {
    title: 'Schedule 1: Daily Inspection Of Trucks, Tractors And Trailers',
    law: 'O. Reg. 199/07, Commercial Motor Vehicle Inspections, Highway Traffic Act',
    url: 'https://www.ontario.ca/laws/regulation/070199',
    statement: 'I Inspected This Vehicle As Required By Ontario Regulation 199/07, Schedule 1.',
    parts: PARTS
  };
})(this);
