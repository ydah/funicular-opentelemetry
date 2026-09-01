FunicularOpenTelemetryExample::Application.routes.draw do
  get "/greet", to: "traces#show"
end
