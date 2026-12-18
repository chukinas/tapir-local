defmodule TapirWeb.BoardMessages do
  @moduledoc "What to tell the estimator when a file action fails."

  def message(:invalid_name) do
    "That name can't be used for a file. Leave out \\ / : * ? \" < > | and a dot at either end."
  end

  def message(:already_exists), do: "There is already a bid with that name."

  def message(:changed_on_disk) do
    "Not saved: the files keep changing outside this page. Reload the page and try again."
  end

  def message(:enoent), do: "The file isn't there. It may have been moved or deleted."
  def message(reason) when is_binary(reason), do: reason
  def message(reason) when is_atom(reason), do: "File error: #{:file.format_error(reason)}."
end
