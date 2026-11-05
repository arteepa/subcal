defmodule SubcalWeb.PageControllerTest do
  use SubcalWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "Tus fechas, en un link"
  end
end
