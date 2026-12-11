# objectives supported by classif.xgboost
# the binary objectives predict a probability, a log odds (margin), or a class index
xgboost_objectives_binary_prob = c("binary:logistic", "reg:logistic")
xgboost_objectives_binary_margin = "binary:logitraw"
xgboost_objectives_binary = c(xgboost_objectives_binary_prob, xgboost_objectives_binary_margin, "binary:hinge")
xgboost_objectives_multiclass = c("multi:softprob", "multi:softmax")
# objectives that predict a class index and therefore no probabilities
xgboost_objectives_response = c("binary:hinge", "multi:softmax")

xgboost_assert_classif_objective = function(objective, n_classes, predict_type) {
  supported = c(xgboost_objectives_binary, xgboost_objectives_multiclass)

  if (!is.character(objective) || length(objective) != 1L || objective %nin% supported) {
    stopf(
      "Objective %s is not supported by 'classif.xgboost'. Supported objectives are %s.",
      if (is.function(objective)) "function" else sprintf("'%s'", str_collapse(as.character(objective))),
      str_collapse(supported, quote = "'")
    )
  }

  if (objective %in% xgboost_objectives_binary && n_classes > 2L) {
    stopf("objective = '%s' does not work with a task with %i classes", objective, n_classes)
  }

  if (predict_type == "prob" && objective %in% xgboost_objectives_response) {
    stopf("objective = '%s' does not work with predict_type = 'prob'", objective)
  }

  objective
}

# calls the function of a simple mlr3 measure like mlr3 does when scoring
xgboost_measure_score = function(measure, ...) {
  invoke(measure$fun, ..., na_value = measure$na_value, .args = measure$param_set$get_values())
}

# mlr3 measure to custom inner measure functions
xgboost_binary_binary_prob = function(pred, dtrain, measure, ...) {
  # label is a vector of labels (0, 1)
  truth = factor(xgboost::getinfo(dtrain, "label"), levels = c(0, 1))
  # pred is a vector of log odds
  # transform log odds to probabilities
  pred = 1 / (1 + exp(-pred))
  xgboost_measure_score(measure, truth = truth, prob = pred, positive = "1")
}

xgboost_binary_classif_prob = function(pred, dtrain, measure, ...) {
  # label is a vector of labels (0, 1)
  truth = factor(xgboost::getinfo(dtrain, "label"), levels = c(0, 1))
  # pred is a vector of log odds
  # transform log odds to probabilities
  pred = 1 / (1 + exp(-pred))
  # multiclass measure needs a matrix of probabilities
  pred_mat = matrix(c(pred, 1 - pred), ncol = 2)
  colnames(pred_mat) = c("1", "0")
  xgboost_measure_score(measure, truth = truth, prob = pred_mat)
}

xgboost_binary_response = function(pred, dtrain, measure, ...) {
  # label is a vector of labels (0, 1)
  truth = factor(xgboost::getinfo(dtrain, "label"), levels = c(0, 1))
  # pred is a vector of log odds
  response = factor(as.integer(pred > 0), levels = c(0, 1))

  if (inherits(measure, "MeasureBinarySimple")) {
    xgboost_measure_score(measure, truth = truth, response = response, positive = "1")
  } else {
    xgboost_measure_score(measure, truth = truth, response = response)
  }
}

xgboost_multiclass_prob = function(pred, dtrain, measure, n_classes, ...) {
  # label is a vector of labels (0, 1, ..., n_classes - 1)
  truth = factor(xgboost::getinfo(dtrain, "label"), levels = seq_len(n_classes) - 1L)

  # pred is a matrix of log odds for each class
  # transform log odds to probabilities
  pred_exp = exp(pred)
  pred_mat = pred_exp / rowSums(pred_exp)
  colnames(pred_mat) = levels(truth)

  xgboost_measure_score(measure, truth = truth, prob = pred_mat)
}

xgboost_multiclass_response = function(pred, dtrain, measure, n_classes, ...) {
  # label is a vector of labels (0, 1, ..., n_classes - 1)
  truth = factor(xgboost::getinfo(dtrain, "label"), levels = seq_len(n_classes) - 1L)

  # pred is a matrix of log odds for each class
  response = factor(max.col(pred, ties.method = "random") - 1, levels = levels(truth))
  xgboost_measure_score(measure, truth = truth, response = response)
}

# convenience function for classif.xgboost
# returns base_margin (vector / matrix) or NULL
xgboost_get_base_margin = function(task, phase = "train", pv) {
  assert_choice(phase, c("train", "predict"))

  # task needs to support offset
  if ("offset" %nin% task$properties) {
    return(NULL)
  }

  is_predict = (phase == "predict")
  use_pred_offset = isTRUE(pv$use_pred_offset)

  # prediction phase but offset disabled
  if (is_predict && !use_pred_offset) {
    return(NULL)
  }

  offset = task$offset
  n_levels = length(task$class_names)

  # binary classification: return vector
  if (n_levels == 2L) {
    return(offset$offset)
  }

  # multiclass: return (n_obs x n_classes) matrix
  # xgboost expects columns ordered by internal label encoding
  # it seems reasonable to reorder according to label (0,1,2,...)
  # which is reverted in the train function due to integer conversion
  reordered_cols = paste0("offset_", rev(levels(task$truth())))
  n_offsets = ncol(offset) - 1L # excluding row_id

  if (length(reordered_cols) != n_offsets) {
    stopf(
      "Task has %i class labels, but %i offset columns are provided",
      n_levels,
      n_offsets
    )
  }

  as_numeric_matrix(offset)[, reordered_cols, drop = FALSE]
}

# xgboost only treats factors as categorical when given a data.frame; keep the matrix path otherwise
xgboost_data = function(data) {
  if (any(map_lgl(data, is.factor))) data else as_numeric_matrix(data)
}
