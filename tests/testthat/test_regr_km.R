skip_if_not_installed("DiceKriging")

test_that("autotest", {
  learner = mlr3::lrn("regr.km", nugget.stability = 1e-8)
  expect_learner(learner)
  capture.output({
    result = run_autotest(learner, exclude = "feat_single", N = 50)
  })
  expect_true(result, info = result$error)
})

test_that("autotest w/ jitter", {
  learner = mlr3::lrn("regr.km", nugget.stability = 1e-8, jitter = 1e-12)
  expect_learner(learner)
  capture.output({
    result = run_autotest(learner, exclude = "feat_single|reordered", N = 50)
  })
  expect_true(result, info = result$error)
})

test_that("type and se.compute can be set", {
  task = tsk("mtcars")
  learner = lrn("regr.km", nugget.stability = 1e-8, control = list(trace = FALSE))
  # DiceKriging relies on partial matching internally
  suppressWarnings(learner$train(task))
  response = learner$predict(task)$response

  learner$param_set$set_values(type = "UK")
  expect_prediction(learner$predict(task))

  learner$param_set$set_values(type = "SK", se.compute = TRUE)
  prediction = learner$predict(task)
  expect_equal(prediction$response, response)
  expect_true(allMissing(prediction$se))

  learner$predict_type = "se"
  learner$param_set$set_values(se.compute = FALSE)
  expect_numeric(learner$predict(task)$se, any.missing = FALSE)
})
