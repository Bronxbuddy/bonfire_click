defmodule Bonfire.Click.Web.AppStatic do
  @moduledoc """
  Serves the Click app (an installable web app) at `/app/`, from the same
  server, so signing in needs no cross-site setup.

  The image build copies the app's built files (`app/dist` in the click repo)
  to `/opt/app/click_app`; set `CLICK_APP_DIR` to serve them from elsewhere.
  `/app` redirects to `/app/`, because the app links its files relatively.
  Unknown paths fall back to `index.html` (the app uses hash routes, so this
  is only a safety net). `index.html` and `sw.js` are never cached for long,
  so a new version reaches people on their next visit.
  """
  @behaviour Plug
  import Plug.Conn

  @no_cache ~w(index.html sw.js manifest.webmanifest)

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%Plug.Conn{} = conn, _opts) do
    cond do
      conn.method not in ["GET", "HEAD"] ->
        conn |> send_resp(405, "") |> halt()

      conn.path_info == [] and not String.ends_with?(conn.request_path, "/") ->
        query = if conn.query_string in [nil, ""], do: "", else: "?" <> conn.query_string

        conn
        |> put_resp_header("location", conn.request_path <> "/" <> query)
        |> send_resp(301, "")
        |> halt()

      true ->
        serve(conn, dir())
    end
  end

  defp serve(conn, dir) do
    requested = if conn.path_info == [], do: ["index.html"], else: conn.path_info

    with true <- safe?(requested),
         path = Path.join([dir | requested]),
         true <- File.regular?(path) do
      send_file_with_headers(conn, path, List.last(requested))
    else
      _ ->
        index = Path.join(dir, "index.html")

        if File.regular?(index) and not asset_request?(requested) do
          send_file_with_headers(conn, index, "index.html")
        else
          conn |> send_resp(404, "Not found") |> halt()
        end
    end
  end

  defp send_file_with_headers(conn, path, name) do
    cache =
      if name in @no_cache,
        do: "no-cache",
        else: "public, max-age=31536000, immutable"

    conn
    |> put_resp_header("cache-control", cache)
    |> put_resp_content_type(content_type(path), nil)
    |> send_file(200, path)
    |> halt()
  end

  defp content_type(path) do
    case Path.extname(path) do
      ".webmanifest" -> "application/manifest+json"
      _ -> MIME.from_path(path)
    end
  end

  # no "..", no hidden files, no absolute segments
  defp safe?(segments),
    do: Enum.all?(segments, &(&1 not in ["", ".", ".."] and not String.starts_with?(&1, ".") and not String.contains?(&1, ["/", "\\", <<0>>])))

  # a missing file with an extension (a script, image...) is a real 404, not a page
  defp asset_request?(segments), do: Path.extname(List.last(segments)) not in ["", ".html"]

  defp dir, do: System.get_env("CLICK_APP_DIR") || "/opt/app/click_app"
end
