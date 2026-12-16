defmodule TapirWeb.PageController do
  use TapirWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
