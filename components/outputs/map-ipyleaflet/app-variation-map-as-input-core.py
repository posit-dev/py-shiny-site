from ipyleaflet import Map
from shiny import App, render, ui
from shinywidgets import output_widget, render_ipyleaflet

app_ui = ui.page_fluid(
    output_widget("map"),
    "Current view (pan or zoom the map)",
    ui.output_code("view"),
    "Last click",
    ui.output_code("click_info"),
)


def server(input, output, session):
    @render_ipyleaflet  # <<
    def map():
        return Map(center=(50.6252978589571, 0.34580993652344), zoom=4)

    @render.code
    def view():
        lat, lng = map.center()  # <<
        return f"Center: {lat:.2f}, {lng:.2f}\nZoom: {map.zoom():g}"  # <<

    @render.code
    def click_info():
        click = map.clicked()  # <<
        if click is None:
            return "Click the map to see its coordinates."
        lat, lng = click["coordinates"]
        return f"Latitude: {lat:.2f}\nLongitude: {lng:.2f}"


app = App(app_ui, server)
