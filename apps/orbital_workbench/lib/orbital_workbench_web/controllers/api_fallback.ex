defmodule OrbitalWorkbenchWeb.ApiFallback do
  @moduledoc "Turns workbench errors into `{\"error\": message}` responses the client can show as-is."
  use OrbitalWorkbenchWeb, :controller

  def call(conn, {:error, :not_found}),
    do: conn |> put_status(:not_found) |> json(%{error: "Not found"})

  def call(conn, {:error, %Ecto.Changeset{} = changeset}) do
    message =
      changeset
      |> Ecto.Changeset.traverse_errors(fn {msg, opts} ->
        Enum.reduce(opts, msg, fn {key, value}, acc ->
          String.replace(acc, "%{#{key}}", to_string(value))
        end)
      end)
      |> Enum.map_join("; ", fn {field, errors} -> "#{field} #{Enum.join(errors, ", ")}" end)

    conn |> put_status(:unprocessable_entity) |> json(%{error: message})
  end

  def call(conn, {:error, [first | _] = issues}),
    do:
      conn
      |> put_status(:unprocessable_entity)
      |> json(%{error: first["message"], issues: issues})

  def call(conn, {:error, message}) when is_binary(message),
    do: conn |> put_status(:unprocessable_entity) |> json(%{error: message})
end
