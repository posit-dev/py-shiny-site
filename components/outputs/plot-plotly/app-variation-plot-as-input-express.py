import plotly.express as px
from palmerpenguins import load_penguins
from shiny.express import render
from shinywidgets import render_plotly

penguins = load_penguins().dropna().reset_index(drop=True)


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


"Clicked point"


@render.code
def click_info():
    point = plot.clicked()  # <<
    if point is None:
        return "Click a point to see its values."
    x, y = point.iloc[0][["x", "y"]]
    return f"Body mass: {x} g\nBill length: {y} mm"


"Selected penguins (drag to select)"


@render.data_frame
def selected():
    return plot.selected_rows(penguins)  # <<
