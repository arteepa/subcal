defmodule SubcalWeb.PageController do
  use SubcalWeb, :controller

  def home(conn, _params) do
    render(conn, :home, page_title: "Comparte tus fechas")
  end
end
