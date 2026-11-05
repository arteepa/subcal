defmodule SubcalWeb.PageController do
  use SubcalWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
