defmodule Tapir.Board.InvalidFileError do
  @moduledoc "Raised when a checklist or bid file can't be read as a board."
  defexception [:message]
end
