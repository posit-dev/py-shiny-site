from ipyleaflet import Map
from shiny.express import render
from shinywidgets import render_ipyleaflet


@render_ipyleaflet  # <<
def map():
    return Map(center=(50.6252978589571, 0.34580993652344), zoom=4)


"Current view (pan or zoom the map)"


@render.code
def view():
    lat, lng = map.center()  # <<
    return f"Center: {lat:.2f}, {lng:.2f}\nZoom: {map.zoom():g}"  # <<


"Last click"


@render.code
def click_info():
    click = map.clicked()  # <<
    if click is None:
        return "Click the map to see its coordinates."
    lat, lng = click["coordinates"]
    return f"Latitude: {lat:.2f}\nLongitude: {lng:.2f}"
