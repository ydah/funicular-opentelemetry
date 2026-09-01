Funicular.start(container: "app") do |router|
  router.get("/greet", to: ExampleGreetingComponent, as: "greet")
end
