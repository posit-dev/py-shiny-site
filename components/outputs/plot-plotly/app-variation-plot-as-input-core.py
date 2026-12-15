import plotly.express as px
from palmerpenguins import load_penguins
from shiny import App, render, ui
from shinywidgets import output_widget, render_plotly

penguins = load_penguins().dropna().reset_index(drop=True)

app_ui = ui.page_fluid(
    output_widget("plot"),
    "Clicked point",
    ui.output_code("click_info"),
    "Selected penguins (drag to select)",
    ui.output_data_frame("selected"),
)


def server(input, output, session):
    @render_plotly(listen_to=["selected_rows"])  # <<
    def plot():
        fig = px.scatter(
            penguins,
            x="body_mass_g",
            y="bill_length_mm",
            color="species",
            custom_data=[penguins.index],  # <<
        )
        return fig.update_layout(
            dragmode="select",
            xaxis_title="Body Mass (g)",
            yaxis_title="Bill Length (mm)",
        )

    @render.code
    def click_info():
        point = plot.clicked()  # <<
        if point is None:
            return "Click a point to see its values."
        x, y = point.iloc[0][["x", "y"]]
        return f"Body mass: {x} g\nBill length: {y} mm"

    @render.data_frame
    def selected():
        return plot.selected_rows(penguins)  # <<


app = App(app_ui, server)
