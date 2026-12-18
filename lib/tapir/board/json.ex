defmodule Tapir.Board.Json do
  @moduledoc """
  JSON whose objects keep their keys in file order, so that saving a file
  changes only the lines that were edited.
  """

  alias Jason.OrderedObject

  def decode(text), do: Jason.decode(text, objects: :ordered_objects)

  def encode(value), do: Jason.encode!(value, pretty: true)

  def object(pairs \\ []), do: %OrderedObject{values: pairs}

  def object?(value), do: is_struct(value, OrderedObject)

  def get(%OrderedObject{values: pairs}, key, default \\ nil) do
    case List.keyfind(pairs, key, 0) do
      {_, value} -> value
      nil -> default
    end
  end

  def has_key?(%OrderedObject{values: pairs}, key), do: List.keymember?(pairs, key, 0)

  @doc "Sets a key: in place when it is already there, else at the end."
  def put(%OrderedObject{values: pairs}, key, value) do
    %OrderedObject{values: List.keystore(pairs, key, 0, {key, value})}
  end

  @doc "Sets the key when `keep?`, removes it otherwise."
  def put_if(object, key, value, keep?) do
    if keep?, do: put(object, key, value), else: delete(object, key)
  end

  def delete(%OrderedObject{values: pairs}, key) do
    %OrderedObject{values: List.keydelete(pairs, key, 0)}
  end

  def drop(object, keys), do: Enum.reduce(keys, object, &delete(&2, &1))
end
