# Fleet cases already run parallel discovery and replay workers. Keep one
# concurrent module per online scheduler so those workers can make progress.
ExUnit.start(exclude: [:integration], max_cases: System.schedulers_online())

Code.require_file("../../../tools/test_support/portable_artifact.exs", __DIR__)
