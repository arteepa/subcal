defmodule SubcalWeb.NotFoundError do
  @moduledoc "Raised by LiveViews when a public resource does not exist; rendered as a 404."
  defexception [:message, plug_status: 404]
end
