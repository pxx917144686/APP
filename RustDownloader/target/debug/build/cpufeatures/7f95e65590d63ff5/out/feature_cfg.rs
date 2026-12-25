#[macro_export]
#[doc(hidden)]
macro_rules! __feature_cfg {
    ($all:tt ["fpmr", $($rest:tt)*] => $body:expr) => {
        $crate::__unless_target_features!(@runtime $body)
    };
    ($all:tt [$feature:tt, $($rest:tt)*] => $body:expr) => {
        $crate::__feature_cfg!($all [$($rest)*] => $body)
    };
    ($all:tt [] => $body:expr) => {
        $crate::__unless_target_features!(@check $all => $body)
    };
}
