-- "Center City" now means all of downtown (its own guide page). Bars tagged with it are around Broad & City Hall.
update establishments set neighborhood = 'Avenue of the Arts / City Hall' where neighborhood = 'Center City';
