defmodule Bonfire.Click.API.Controller do
  @moduledoc "Click's JSON API for the Click app, at `/api/click/v1`. Every call but the first needs a signed-in person (an OAuth token from the server's own sign-in page)."
  use Bonfire.UI.Common.Web, :controller

  alias Bonfire.Click.API
  alias Bonfire.Click.API.JSON, as: View

  @doc "What this server can do. Open to anyone, so the app can check before signing in."
  def info(conn, _params), do: json(conn, %{version: 1, features: API.features()})

  def people(conn, _params), do: with_user(conn, &json(conn, Enum.map(API.people(&1), fn p -> View.person(p) end)))
  def rings(conn, _params), do: with_user(conn, &json(conn, API.rings(&1)))
  def cliques(conn, _params), do: with_user(conn, &json(conn, API.cliques(&1)))

  def create_clique(conn, params),
    do: with_user(conn, &reply(conn, API.create_clique(&1, params["name"], params["kind"], params["person_ids"])))

  def delete_clique(conn, %{"id" => id}),
    do: with_user(conn, &reply(conn, API.delete_clique(&1, id), fn _ -> send_resp(conn, 204, "") end))

  def upcoming(conn, _params), do: with_user(conn, &json(conn, Enum.map(API.upcoming(&1), fn g -> View.gathering(g) end)))

  def show(conn, %{"id" => id}), do: with_user(conn, &gathering(conn, API.gathering(&1, id)))
  def create(conn, params), do: with_user(conn, &gathering(conn, API.create(&1, params)))
  def answer(conn, %{"id" => id} = params), do: with_user(conn, &gathering(conn, API.answer(&1, id, params["answer"])))
  def unanswer(conn, %{"id" => id}), do: with_user(conn, &gathering(conn, API.answer(&1, id, nil)))

  def bring(conn, %{"id" => id} = params),
    do: with_user(conn, &gathering(conn, API.claim(&1, id, params["item_id"], params["mine"] == true)))

  @doc "The event as a calendar file. Works without signing in for public events; otherwise the boundary decides."
  def ics(conn, %{"id" => id}) do
    case API.gathering(current_user(conn), id) do
      {:ok, g} ->
        conn
        |> put_resp_content_type("text/calendar")
        |> put_resp_header("content-disposition", ~s(attachment; filename="click-event.ics"))
        |> send_resp(200, View.ics(g))

      _ ->
        json_error(conn, 404, l("This isn't here, or you can't see it."))
    end
  end

  def post(conn, params), do: with_user(conn, &reply(conn, API.post(&1, params["text"], params["audience"])))

  defp gathering(conn, {:ok, g}), do: json(conn, View.gathering(g))
  defp gathering(conn, other), do: reply(conn, other)

  defp reply(conn, result, on_ok \\ nil)
  defp reply(conn, {:ok, value}, nil), do: json(conn, value)
  defp reply(_conn, {:ok, value}, on_ok), do: on_ok.(value)
  defp reply(conn, {:error, :not_found}, _), do: json_error(conn, 404, l("This isn't here, or you can't see it."))
  defp reply(conn, {:error, message}, _) when is_binary(message), do: json_error(conn, 422, message)

  defp reply(conn, {:error, %Ecto.Changeset{} = cs}, _),
    do: json_error(conn, 422, Bonfire.Common.Errors.error_msg(cs) |> to_string())

  defp reply(conn, other, _) do
    Untangle.error(other, "Click API")
    json_error(conn, 422, l("That didn't work. Please try again."))
  end

  defp json_error(conn, status, message), do: conn |> put_status(status) |> json(%{error: message})

  defp with_user(conn, fun) do
    case current_user(conn) do
      %{} = user -> fun.(user)
      _ -> json_error(conn, 401, l("Please sign in."))
    end
  end
end
