class ExampleGreetingComponent < Funicular::Component
  def initialize_state
    { title: "Default title" }
  end

  def render
    ExampleTraceRecord.probe
    div(class: "greeting") { h1 { state[:title] } }
  end
end
