//! Reads a LightGBM model file and answers one question: how much does this look like the harmful files it learned from?

pub struct Model { trees: Vec<Tree>, pub features: usize }
struct Tree { feature: Vec<u32>, threshold: Vec<f64>, kind: Vec<u8>, left: Vec<i32>, right: Vec<i32>, leaf: Vec<f64>, cat_at: Vec<usize>, cat: Vec<u32> }

fn list<T: std::str::FromStr>(s: &str) -> Option<Vec<T>> { s.split_ascii_whitespace().map(|x| x.parse().ok()).collect() }

impl Model {
    pub fn parse(text: &str) -> Option<Model> {
        let mut blocks = text.split("\nTree=");
        let head = blocks.next()?;
        if !head.contains("objective=binary") { return None; }
        let features = head.lines().find_map(|l| l.strip_prefix("max_feature_idx="))?.parse::<usize>().ok()? + 1;
        let mut trees = vec![];
        for b in blocks {
            let get = |k: &str| b.lines().take_while(|l| *l != "end of trees").find_map(|l| l.strip_prefix(k)?.strip_prefix('='));
            let t = Tree {
                feature: list(get("split_feature").unwrap_or(""))?,
                threshold: list(get("threshold").unwrap_or(""))?,
                kind: list(get("decision_type").unwrap_or(""))?,
                left: list(get("left_child").unwrap_or(""))?,
                right: list(get("right_child").unwrap_or(""))?,
                leaf: list(get("leaf_value")?)?,
                cat_at: list(get("cat_boundaries").unwrap_or(""))?,
                cat: list(get("cat_threshold").unwrap_or(""))?,
            };
            // Checked once here, so walking the tree can't leave it or go round in circles.
            let n = t.feature.len();
            let child = |i: usize, c: i32| if c < 0 { (!c as usize) < t.leaf.len() } else { c as usize > i && (c as usize) < n };
            let fine = [t.threshold.len(), t.kind.len(), t.left.len(), t.right.len()] == [n; 4] && !t.leaf.is_empty()
                && (0..n).all(|i| (t.feature[i] as usize) < features && child(i, t.left[i]) && child(i, t.right[i]));
            if !fine { return None; }
            trees.push(t);
        }
        (!trees.is_empty()).then_some(Model { trees, features })
    }

    /// 0 for harmless, 1 for harmful
    pub fn score(&self, v: &[f32]) -> f64 {
        if v.len() < self.features { return 0.; }
        let sum: f64 = self.trees.iter().map(|t| t.walk(v)).sum();
        1. / (1. + (-sum).exp())
    }
}

impl Tree {
    fn walk(&self, v: &[f32]) -> f64 {
        if self.feature.is_empty() { return self.leaf[0]; }
        let mut i = 0i32;
        while i >= 0 {
            let n = i as usize;
            let x = v[self.feature[n] as usize] as f64;
            let kind = self.kind[n];
            let left = if kind & 1 != 0 {
                let c = self.threshold[n] as usize;
                let set = self.cat_at.get(c).zip(self.cat_at.get(c + 1)).and_then(|(&a, &b)| self.cat.get(a..b)).unwrap_or(&[]);
                !x.is_nan() && x >= 0. && set.get(x as usize / 32).map_or(false, |w| w >> (x as usize % 32) & 1 != 0)
            } else {
                // Missing values: 0 none, 1 zero, 2 "not a number"
                let missing = match kind >> 2 & 3 { 1 => x.is_nan() || x.abs() <= 1e-35, 2 => x.is_nan(), _ => false };
                if missing { kind & 2 != 0 } else { (if x.is_nan() { 0. } else { x }) <= self.threshold[n] }
            };
            i = if left { self.left[n] } else { self.right[n] };
        }
        self.leaf[!i as usize]
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const T: &str = "tree\nversion=v4\nmax_feature_idx=2\nobjective=binary sigmoid:1\n\nTree=0\nnum_leaves=3\nsplit_feature=0 2\nthreshold=1.5 0\ndecision_type=2 1\nleft_child=1 -1\nright_child=-3 -2\nleaf_value=-2 2 0.5\ncat_boundaries=0 1\ncat_threshold=5\n\n\nTree=1\nnum_leaves=1\nleaf_value=0.25\n\nend of trees\n";
    fn odds(p: f64) -> f64 { (p / (1. - p)).ln() }
    #[test]
    fn walks_trees() {
        let m = Model::parse(T).unwrap();
        assert!((odds(m.score(&[2., 0., 0.])) - 0.75).abs() < 1e-9);
        assert!((odds(m.score(&[1., 0., 2.])) + 1.75).abs() < 1e-9); // 2 is in the set 0b101
        assert!((odds(m.score(&[1., 0., 1.])) - 2.25).abs() < 1e-9);
    }
    #[test]
    fn refuses_broken_trees() {
        assert!(Model::parse(&T.replace("left_child=1 -1", "left_child=0 -1")).is_none()); // would never end
        assert!(Model::parse(&T.replace("right_child=-3 -2", "right_child=-9 -2")).is_none());
        assert!(Model::parse(&T.replace("split_feature=0 2", "split_feature=0 7")).is_none());
        assert!(Model::parse("").is_none());
    }
}
