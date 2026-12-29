// Changing shapes: joining and cutting, rounding, hollowing, offsetting and placing.
#include "Bridge.hpp"

#include <BOPAlgo_GlueEnum.hxx>
#include <BRepAlgoAPI_Common.hxx>
#include <BRepAlgoAPI_Cut.hxx>
#include <BRepAlgoAPI_Fuse.hxx>
#include <BRepBuilderAPI_Copy.hxx>
#include <BRepBuilderAPI_Transform.hxx>
#include <BRepCheck_Analyzer.hxx>
#include <BRepFilletAPI_MakeChamfer.hxx>
#include <BRepFilletAPI_MakeFillet.hxx>
#include <BRepFilletAPI_MakeFillet2d.hxx>
#include <BRepGProp.hxx>
#include <BRepOffsetAPI_DraftAngle.hxx>
#include <BRepOffsetAPI_MakeOffset.hxx>
#include <BRepOffsetAPI_MakeOffsetShape.hxx>
#include <BRepOffsetAPI_MakeThickSolid.hxx>
#include <BRep_Tool.hxx>
#include <GProp_GProps.hxx>
#include <Geom_Surface.hxx>
#include <Message_ProgressIndicator.hxx>
#include <NCollection_Array1.hxx>
#include <NCollection_List.hxx>
#include <Precision.hxx>
#include <ShapeUpgrade_UnifySameDomain.hxx>
#include <TopLoc_Location.hxx>
#include <gp_Ax1.hxx>
#include <gp_Ax2.hxx>
#include <gp_Pln.hxx>
#include <gp_Pnt2d.hxx>
#include <gp_Trsf.hxx>

#include <algorithm>
#include <chrono>
#include <set>
#include <utility>
#include <vector>

// MARK: - Joining and cutting

namespace {

// stops an operation that takes too long: a shape that crosses itself can keep Open Cascade busy for ever
class Deadline : public Message_ProgressIndicator {
public:
    explicit Deadline(double seconds)
        : end(std::chrono::steady_clock::now() +
              std::chrono::duration_cast<std::chrono::steady_clock::duration>(std::chrono::duration<double>(seconds))) {}
    bool passed() const { return std::chrono::steady_clock::now() > end; }

protected:
    bool UserBreak() override { return passed(); }
    void Show(const Message_ProgressScope &, const bool) override {}

private:
    const std::chrono::steady_clock::time_point end;
};

TopoDS_Shape combined(BRepAlgoAPI_BooleanOperation &operation, KBIn a, KBIn b, double fuzzy, int32_t glue, double seconds) {
    NCollection_List<TopoDS_Shape> bases, tools;
    bases.Append(a->shape);
    tools.Append(b->shape);
    operation.SetArguments(bases);
    operation.SetTools(tools);
    operation.SetNonDestructive(true);  // the shapes are used again, maybe on another thread
    if (fuzzy > 0) operation.SetFuzzyValue(fuzzy);
    if (glue > 0) operation.SetGlue(glue == 1 ? BOPAlgo_GlueShift : BOPAlgo_GlueFull);
    const occ::handle<Deadline> deadline = seconds > 0 && isFinite(seconds) ? new Deadline(seconds) : nullptr;
    operation.Build(Message_ProgressIndicator::Start(deadline));
    if (!operation.IsDone() || operation.HasErrors()) return TopoDS_Shape();
    return operation.Shape();
}

}  // namespace

KBMade kbBoolean(KBIn a, KBIn b, KBBoolean kind, double fuzzy, int32_t glue, double seconds) {
    return made([&] {
        switch (kind) {
        case KBJoin: {
            BRepAlgoAPI_Fuse join;
            return combined(join, a, b, fuzzy, glue, seconds);
        }
        case KBCut: {
            BRepAlgoAPI_Cut cut;
            return combined(cut, a, b, fuzzy, glue, seconds);
        }
        case KBCommon: {
            BRepAlgoAPI_Common common;
            return combined(common, a, b, fuzzy, glue, seconds);
        }
        }
        return TopoDS_Shape();
    });
}

KBMade kbCut(KBIn shape, KBIn tool, double seconds, bool *missed) {
    return made([&] {
        BRepAlgoAPI_Cut cut;
        const TopoDS_Shape result = combined(cut, shape, tool, 0, 0, seconds);
        double before, after;
        KBShape left{result};
        *missed = !result.IsNull() && kbVolume(shape, &before) &&
                  ((!cut.HasModified() && !cut.HasDeleted()) || (kbVolume(&left, &after) && after > before - 1e-3));
        return result;
    });
}

// MARK: - Rounding and chamfering

// Open Cascade also calls it done when roundings overlap, when it splits the solid, and when it changes nothing
static TopoDS_Shape sound(BRepBuilderAPI_MakeShape &operation, const TopoDS_Shape &from) {
    operation.Build();
    if (!operation.IsDone()) return TopoDS_Shape();
    const TopoDS_Shape result = operation.Shape();
    if (result.IsNull() || !BRepCheck_Analyzer(result).IsValid()) return TopoDS_Shape();
    if (parts(result, TopAbs_SOLID).Extent() != parts(from, TopAbs_SOLID).Extent()) return TopoDS_Shape();
    if (parts(result, TopAbs_FACE).Extent() == parts(from, TopAbs_FACE).Extent()) {
        GProp_GProps before, after;
        BRepGProp::VolumeProperties(from, before);
        BRepGProp::VolumeProperties(result, after);
        if (std::abs(after.Mass() - before.Mass()) <= 1e-9 * std::abs(before.Mass())) return TopoDS_Shape();
    }
    return result;
}

KBMade kbFillet(KBIn shape, const int32_t *edges, const double *starts, const double *ends, int32_t count) {
    return made([&] {
        if (count <= 0) return TopoDS_Shape();
        BRepFilletAPI_MakeFillet fillet(shape->shape);
        const ShapeMap all = parts(shape->shape, TopAbs_EDGE);
        for (int32_t i = 0; i < count; i++) {
            const TopoDS_Shape edge = part(all, edges[i]);
            if (edge.IsNull() || !(starts[i] > 0) || (ends && !(ends[i] > 0))) return TopoDS_Shape();
            if (ends) fillet.Add(starts[i], ends[i], TopoDS::Edge(edge));
            else fillet.Add(starts[i], TopoDS::Edge(edge));
        }
        return sound(fillet, shape->shape);
    });
}

KBMade kbFilletAlong(KBIn shape, const int32_t *edges, const int32_t *counts, int32_t count, const double *places, const double *radii) {
    return made([&] {
        BRepFilletAPI_MakeFillet fillet(shape->shape);
        const ShapeMap all = parts(shape->shape, TopAbs_EDGE);
        for (int32_t i = 0; i < count; i++) {
            const TopoDS_Shape edge = part(all, edges[i]);
            if (edge.IsNull()) return TopoDS_Shape();
            fillet.Add(TopoDS::Edge(edge));
        }
        // the radii after all the edges, as those that run into each other are rounded as one
        for (int32_t i = 0; i < count; i++) {
            if (counts[i] < 1) return TopoDS_Shape();
            NCollection_Array1<gp_Pnt2d> law(1, counts[i]);
            for (int32_t k = 0; k < counts[i]; k++, places++, radii++) {
                const bool rises = k == 0 || *places > places[-1];
                if (!rises || !(*places >= 0 && *places <= 1) || !(*radii > 0)) return TopoDS_Shape();
                law(k + 1) = gp_Pnt2d(*places, *radii);
            }
            const TopoDS_Edge edge = TopoDS::Edge(part(all, edges[i]));
            const int run = fillet.Contour(edge);
            for (int k = 1; run > 0 && k <= fillet.NbEdges(run); k++) {
                if (fillet.Edge(run, k).IsSame(edge)) fillet.SetRadius(law, run, k);
            }
        }
        return fillet.NbContours() > 0 ? sound(fillet, shape->shape) : TopoDS_Shape();
    });
}

KBNumbers kbFilletEdges(KBIn shape, const int32_t *edges, int32_t count) {
    return answer(KBNumbers{nullptr, 0}, [&] {
        BRepFilletAPI_MakeFillet fillet(shape->shape);
        const ShapeMap all = parts(shape->shape, TopAbs_EDGE);
        for (int32_t i = 0; i < count; i++) {
            const TopoDS_Shape edge = part(all, edges[i]);
            if (!edge.IsNull()) fillet.Add(1, TopoDS::Edge(edge));  // the radius doesn't matter, nothing is built
        }
        std::vector<double> found;
        for (int run = 1; run <= fillet.NbContours(); run++) {
            for (int i = 1; i <= fillet.NbEdges(run); i++) {
                const TopoDS_Edge &edge = fillet.Edge(run, i);
                found.push_back(all.FindIndex(edge) - 1);
                found.push_back(edge.Orientation() == TopAbs_REVERSED);
            }
        }
        if (found.empty()) return KBNumbers{nullptr, 0};
        auto *numbers = allocate<double>(int32_t(found.size()));
        std::copy(found.begin(), found.end(), numbers);
        return KBNumbers{numbers, int32_t(found.size() / 2)};
    });
}

KBMade kbChamfer(KBIn shape, const int32_t *edges, const double *distances, int32_t count) {
    return made([&] {
        if (count <= 0) return TopoDS_Shape();
        BRepFilletAPI_MakeChamfer chamfer(shape->shape);
        const ShapeMap all = parts(shape->shape, TopAbs_EDGE);
        for (int32_t i = 0; i < count; i++) {
            const TopoDS_Shape edge = part(all, edges[i]);
            if (edge.IsNull() || !(distances[i] > 0)) return TopoDS_Shape();
            chamfer.Add(distances[i], TopoDS::Edge(edge));
        }
        return sound(chamfer, shape->shape);
    });
}

KBMade kbFillet2D(KBIn face, const int32_t *vertices, const double *radii, int32_t count) {
    return made([&] {
        const TopoDS_Shape flat = part(parts(face->shape, TopAbs_FACE), 0);
        if (flat.IsNull() || count <= 0) return TopoDS_Shape();
        BRepFilletAPI_MakeFillet2d fillet(TopoDS::Face(flat));
        const ShapeMap all = parts(flat, TopAbs_VERTEX);
        for (int32_t i = 0; i < count; i++) {
            const TopoDS_Shape vertex = part(all, vertices[i]);
            if (vertex.IsNull() || !(radii[i] > 0)) return TopoDS_Shape();
            fillet.AddFillet(TopoDS::Vertex(vertex), radii[i]);  // a corner without room for it stays sharp
        }
        fillet.Build();
        return fillet.IsDone() && BRepCheck_Analyzer(fillet.Shape()).IsValid() ? fillet.Shape() : TopoDS_Shape();
    });
}

KBMade kbChamfer2D(KBIn face, const int32_t *edges, const double *distances, int32_t count) {
    return made([&] {
        const TopoDS_Shape flat = part(parts(face->shape, TopAbs_FACE), 0);
        if (flat.IsNull() || count <= 0) return TopoDS_Shape();
        BRepFilletAPI_MakeFillet2d chamfer(TopoDS::Face(flat));
        const ShapeMap all = parts(flat, TopAbs_EDGE);
        std::set<std::pair<int32_t, int32_t>> taken;  // the same corner twice crashes Open Cascade
        for (int32_t i = 0; i < count; i++) {
            const int32_t a = edges[2 * i], b = edges[2 * i + 1];
            const TopoDS_Shape one = part(all, a), other = part(all, b);
            if (one.IsNull() || other.IsNull() || a == b || !(distances[i] > 0)) return TopoDS_Shape();
            if (!taken.insert(std::minmax(a, b)).second) return TopoDS_Shape();
            chamfer.AddChamfer(TopoDS::Edge(one), TopoDS::Edge(other), distances[i], distances[i]);
            if (chamfer.Status() != ChFi2d_IsDone) return TopoDS_Shape();
        }
        chamfer.Build();
        return chamfer.IsDone() && BRepCheck_Analyzer(chamfer.Shape()).IsValid() ? chamfer.Shape() : TopoDS_Shape();
    });
}

// MARK: - Drafting, hollowing and offsetting

KBMade kbDraft(KBIn shape, const int32_t *faces, int32_t count, KBVector pull, double angle, KBVector at, KBVector normal) {
    return made([&] {
        if (count <= 0) return TopoDS_Shape();
        BRepOffsetAPI_DraftAngle draft(shape->shape);
        const ShapeMap all = parts(shape->shape, TopAbs_FACE);
        const gp_Pln neutral(point(at), direction(normal));
        for (int32_t i = 0; i < count; i++) {
            const TopoDS_Shape face = part(all, faces[i]);
            if (face.IsNull()) return TopoDS_Shape();
            draft.Add(TopoDS::Face(face), direction(pull), angle, neutral);
            if (!draft.AddDone()) return TopoDS_Shape();
        }
        draft.Build();
        return draft.IsDone() ? draft.Shape() : TopoDS_Shape();
    });
}

KBMade kbShell(KBIn shape, const int32_t *openFaces, int32_t count, double thickness) {
    return made([&] {
        if (count <= 0) return TopoDS_Shape();  // it would come out smaller, not hollow
        const ShapeMap all = parts(shape->shape, TopAbs_FACE);
        NCollection_List<TopoDS_Shape> open;
        for (int32_t i = 0; i < count; i++) {
            const TopoDS_Shape face = part(all, openFaces[i]);
            if (face.IsNull()) return TopoDS_Shape();
            open.Append(face);
        }
        BRepOffsetAPI_MakeThickSolid thick;
        thick.MakeThickSolidByJoin(shape->shape, open, thickness, 1e-6);
        return thick.IsDone() ? thick.Shape() : TopoDS_Shape();
    });
}

static GeomAbs_JoinType joinType(int32_t join) {
    return join == 1 ? GeomAbs_Tangent : join == 2 ? GeomAbs_Intersection : GeomAbs_Arc;
}

KBMade kbOffset(KBIn shape, double distance, double tolerance, int32_t join, bool removeInternalEdges) {
    return made([&] {
        if (!isFinite(distance) || !isFinite(tolerance)) return TopoDS_Shape();
        BRepOffsetAPI_MakeOffsetShape offset;
        offset.PerformByJoin(shape->shape, distance, tolerance, BRepOffset_Skin, false, false, joinType(join), removeInternalEdges);
        return offset.IsDone() ? offset.Shape() : TopoDS_Shape();
    });
}

KBMade kbOffsetFace(KBIn face, double distance, int32_t join) {
    return made([&] {
        const TopoDS_Shape flat = part(parts(face->shape, TopAbs_FACE), 0);
        if (flat.IsNull()) return TopoDS_Shape();
        BRepOffsetAPI_MakeOffset offset(TopoDS::Face(flat), joinType(join));
        offset.Perform(distance);
        return offset.IsDone() ? offset.Shape() : TopoDS_Shape();
    });
}

KBMade kbUnify(KBIn shape, bool edges, bool faces, bool splines) {
    return made([&] {
        // it can change what it is given, so it gets a copy
        const TopoDS_Shape own = BRepBuilderAPI_Copy(shape->shape).Shape();
        const occ::handle<ShapeUpgrade_UnifySameDomain> unify = new ShapeUpgrade_UnifySameDomain(own, edges, faces, splines);
        unify->Build();
        return unify->Shape();
    });
}

// MARK: - Copies and directions

KBMade kbCopy(KBIn shape, bool geometry, bool mesh) {
    return made([&] { return BRepBuilderAPI_Copy(shape->shape, geometry, mesh).Shape(); });
}

KBMade kbForward(KBIn shape) {
    return made([&] {
        GProp_GProps inside;
        BRepGProp::VolumeProperties(shape->shape, inside);
        return inside.Mass() < 0 ? shape->shape.Reversed() : shape->shape;
    });
}

// MARK: - Placing

// an imported mesh: faces of triangles, with no surface under them
static bool isMeshOnly(const TopoDS_Shape &shape) {
    const ShapeMap faces = parts(shape, TopAbs_FACE);
    for (int i = 1; i <= faces.Extent(); i++) {
        TopLoc_Location place;
        if (BRep_Tool::Surface(TopoDS::Face(faces(i)), place).IsNull()) return true;
    }
    return false;
}

static TopoDS_Shape moved(KBIn shape, const gp_Trsf &by) {
    const bool mesh = isMeshOnly(shape->shape);
    const bool rigid = std::abs(by.ScaleFactor() - 1) < 1e-12 && !by.IsNegative();
    if (mesh && rigid) return shape->shape.Moved(TopLoc_Location(by));
    BRepBuilderAPI_Transform transform(shape->shape, by, true, mesh);
    return transform.IsDone() ? transform.Shape() : TopoDS_Shape();
}

KBMade kbMove(KBIn shape, KBVector by) {
    return made([&] {
        gp_Trsf move;
        move.SetTranslation(vector(by));
        return moved(shape, move);
    });
}

KBMade kbRotate(KBIn shape, KBVector axis, double angle) {
    return made([&] {
        gp_Trsf turn;
        turn.SetRotation(gp_Ax1(gp::Origin(), direction(axis)), angle);
        return moved(shape, turn);
    });
}

KBMade kbScale(KBIn shape, double factor) {
    return made([&] {
        if (!isFinite(factor) || std::abs(factor) < gp::Resolution()) return TopoDS_Shape();
        gp_Trsf scale;
        scale.SetScale(gp::Origin(), factor);
        return moved(shape, scale);
    });
}

KBMade kbMirror(KBIn shape, KBVector normal, KBVector origin) {
    return made([&] {
        gp_Trsf mirror;
        mirror.SetMirror(gp_Ax2(point(origin), direction(normal)));
        return moved(shape, mirror);
    });
}

KBMade kbPlace(KBIn shape, const double *m) {
    return made([&] {
        gp_Trsf place;
        place.SetValues(m[0], m[1], m[2], m[9], m[3], m[4], m[5], m[10], m[6], m[7], m[8], m[11]);
        return moved(shape, place);
    });
}
