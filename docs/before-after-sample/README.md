# Before and After sample (10 Dec 2026)

Sample page only, not in the app. Andrew asked for a sample before any build.

`make.py` fakes what an AI image edit would return: it warps a drawn 2 Panel Shaker slab
(proportions from measurement-app/2-panel-shaker.jpg) into the doorway of `before-photo.jpg`
(from the sales deck), keeps the room light, and adds the Eller Kinsler Matte Black lever
(measurement-app/fc21-elr622-kin.jpg). It writes before.jpg and after.jpg in /tmp/bawork.
`page.html` + `print.js` (Playwright) make the estimate style page.

A real build would send the CompanyCam "before" photo plus the door style and handle photos
to an image editing model from an edge function and drop the result into contractPdf.

Sample d (Andrew's own photo of a double 6 panel opening, not committed): d-straighten.py squares the photo from the slab corners, d-make-double.py puts a 1 Panel Shaker on each leaf with R Latitude Collins Chrome levers, d-fill-corners.py fills the empty corners left by straightening.
